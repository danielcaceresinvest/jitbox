# jitbox

Runners efímeros, just-in-time, de GitHub Actions en Docker en tu Mac. Linux y Windows (WSL 2) son experimentales.

jitbox convierte un Mac con Docker Desktop en un grupo de runners de GitHub Actions limpios y de un solo uso para tus repositorios **privados**. Cada job obtiene un contenedor nuevo con su propio daemon de Docker dentro, y el contenedor se elimina cuando el job termina, igual que un runner alojado en GitHub.

[English](README.md)

> [!WARNING]
> Un runner self-hosted ejecuta el código de tus workflows en tu máquina, en un contenedor **privilegiado**. Usa jitbox solo con repositorios privados cuyo código sea de confianza. jitbox rechaza repositorios públicos. Lee [docs/security.md](docs/security.md) (en inglés) antes de empezar.

## Por qué

- **Se te acabaron los minutos de los runners alojados en GitHub**, o tu suite de tests tarda más en correr en 2 CPUs compartidas que en tu portátil.
- **Quieres la higiene de los runners alojados en tu propio hardware.** Cada job obtiene un contenedor nuevo. Nada se filtra de un job al siguiente: ni cachés, ni imágenes de Docker, ni procesos sobrantes.
- **Tus jobs usan Docker.** `docker compose up`, `supabase start` o Testcontainers funcionan igual que en `ubuntu-latest`, porque `dockerd` se ejecuta dentro del contenedor del job. Los puertos quedan en el `127.0.0.1` propio del runner. Los jobs nunca ven el socket de Docker de tu Mac, así que no pueden tocar tus contenedores locales.

## Cómo funciona

```
 jitbox start ──► supervisor (one per instance, runs in the background)
                    │
                    │  1. POST /repos/{repo}/actions/runners/generate-jitconfig
                    │     (one-time runner credential, kept in memory only)
                    │  2. docker run --privileged … jitbox-runner
                    │     credential piped through stdin, never on disk or argv
                    ▼
              ┌───────────────────────────────┐
              │ container (one job)           │
              │  dockerd  ◄── your job's      │
              │  runner        docker calls   │
              └───────────────────────────────┘
                    │  3. job done: runner exits, container and volume removed
                    └─► back to 1
```

- **Runners just-in-time.** Cada runner se registra para exactamente un job mediante la [API JIT](https://docs.github.com/en/rest/actions/self-hosted-runners#create-configuration-for-a-just-in-time-runner-for-a-repository) de GitHub. No hay ningún token de registro de larga duración que guardar.
- **Docker dentro del contenedor.** Funciona como `docker:dind`, pero dentro del propio runner, así que los contenedores del job comparten su red.
- **Consciente del reposo.** Si el Mac entra en reposo a mitad de un job, el supervisor descarta ese contenedor cuando el Mac se despierta, elimina de GitHub el runner obsoleto y registra uno nuevo. Mientras haya un supervisor en marcha, `caffeinate` impide que el Mac entre en reposo por inactividad.
- **Varias instancias.** Cada instancia es su propio supervisor con CPUs fijadas (`--cpuset-cpus`), un límite de memoria y un límite de procesos. Una instancia solo elimina los contenedores y runners inactivos que llevan su nombre (`JITBOX_NAME`) y su número, y nunca un runner ocupado. jitbox no deja arrancar dos supervisores con el mismo nombre e instancia en un Mac. Da a cada máquina, y a cada configuración que sirva otro repositorio, su propio `JITBOX_NAME`.

## Requisitos

- macOS con [Docker Desktop](https://www.docker.com/products/docker-desktop/) (Apple silicon o Intel). Linux con Docker Engine y Windows con WSL 2 son **experimentales**: en [docs/platforms.md](docs/platforms.md) están la instalación y lo que falta, y en [CONTRIBUTING.md](CONTRIBUTING.md), cómo ayudar a probarlos (ambos en inglés).
- [GitHub CLI](https://cli.github.com) (`gh`) con una sesión que sea **admin** del repositorio. GitHub exige ser admin para registrar runners. Basta con un token de grano fino con *Administration: Read and write* en ese único repositorio, exportado como `GH_TOKEN`.
- bash 3.2 o más reciente (el que viene con macOS sirve).

## Instalación

Con Homebrew:

```sh
brew install danielcaceresinvest/tap/jitbox
```

Desde el código fuente:

```sh
git clone https://github.com/danielcaceresinvest/jitbox.git
ln -s "$PWD/jitbox/bin/jitbox" /usr/local/bin/jitbox   # or anywhere on your PATH
```

## Inicio rápido

```sh
mkdir -p ~/.config/jitbox
echo 'JITBOX_REPO=your-org/your-private-repo' >> ~/.config/jitbox/config
jitbox doctor     # checks Docker, gh, the repository and the sizing
jitbox start      # builds the image and starts the supervisor
jitbox status
```

Después, apunta los runners en un workflow:

```yaml
jobs:
  test:
    runs-on: [self-hosted, linux, jitbox]
    steps:
      - uses: actions/checkout@v7
      - run: docker compose up -d && npm test
```

Todos los runners de jitbox llevan las etiquetas `self-hosted`, `linux`, su arquitectura (`arm64` en Apple silicon, `x64` en Intel), `jitbox` y `jitbox-<name>`, donde `<name>` identifica la máquina. Cambia las cuatro primeras con `JITBOX_LABELS`.

## Comandos

| Comando | Qué hace |
|---|---|
| `jitbox start [N]` | Construye la imagen y arranca la instancia N, o todas las `JITBOX_INSTANCES`. |
| `jitbox run [N]` | Lo mismo que `start`, pero en primer plano: muestra los logs y lo detiene todo con Ctrl-C o al cerrar la terminal. Úsalo en Windows. |
| `jitbox stop [N]` | Detiene la instancia N, o todas. Elimina sus contenedores y sus runners inactivos. Un job que esté en ejecución falla, y lo vuelves a ejecutar desde GitHub. |
| `jitbox status` | Lista los supervisores, los contenedores y los runners de esta máquina en GitHub. |
| `jitbox logs [N]` | Sigue los logs del supervisor. Cada contenedor también deja un log en `~/.jitbox/`, y se conservan los últimos 30 por instancia. |
| `jitbox doctor` | Comprueba Docker, `gh`, la visibilidad del repositorio, los permisos de admin, el dimensionado de CPU y memoria, y la versión del runner. |
| `jitbox check-update` | Sale con 0 si la imagen del runner es la última versión de `actions/runner`, con 1 si existe una más nueva y con 2 si no se sabe. |
| `jitbox config` | Muestra los ajustes en vigor. |

Después de reiniciar, vuelve a ejecutar `jitbox start`. Los supervisores no se arrancan solos.

## Configuración

Los ajustes vienen de variables de entorno o del archivo `~/.config/jitbox/config` (`$XDG_CONFIG_HOME/jitbox/config` si la defines), en líneas `KEY=value`. El entorno tiene prioridad. El archivo se lee, nunca se ejecuta. `JITBOX_CONFIG` apunta a otro archivo. Haz `jitbox stop` antes de cambiar `JITBOX_NAME` o `JITBOX_STATE`: `stop` encuentra los supervisores por su nombre.

| Variable | Valor por defecto | Significado |
|---|---|---|
| `JITBOX_REPO` | (obligatorio) | `owner/repo`. Debe ser privado o interno. |
| `JITBOX_INSTANCES` | `1` | Instancias que arranca `start`. Cada una atiende un job a la vez. Como máximo 8. |
| `JITBOX_CPUS_PER_INSTANCE` | `2` | CPUs fijadas por instancia: la instancia 1 usa 0-1, la 2 usa 2-3, y así sucesivamente. |
| `JITBOX_CPUS_<N>` | | Conjunto de CPUs explícito para la instancia N, como `4-5` o `0,2`. |
| `JITBOX_MEMORY` | `6g` | Límite de memoria por contenedor, incluidos los contenedores que el job arranca dentro. Sin swap. |
| `JITBOX_PIDS` | `32768` | Límite de procesos por contenedor, para que un job descontrolado no agote la VM de Docker. |
| `JITBOX_RESERVED_PORTS` | | Puertos que se deben mantener fuera del rango efímero del contenedor, como `54320-54329` para Supabase. |
| `JITBOX_SHM_SIZE` | 64m de Docker | Tamaño de `/dev/shm`, como `2g` para tests de navegador. |
| `JITBOX_LABELS` | `self-hosted linux <arch> jitbox` | Etiquetas del runner. `jitbox-<name>` se añade siempre. |
| `JITBOX_NAME` | `LocalHostName` en macOS; si no, el nombre corto del host | Identifica esta máquina en los nombres de contenedores y runners (minúsculas, dígitos, guiones, hasta 20 caracteres; un nombre de host más largo se corta y lleva un hash corto). Tiene que ser único por máquina, y por repositorio en una misma máquina. |
| `JITBOX_RUNNER_GROUP_ID` | `1` | Grupo de runners (1 es el grupo por defecto). |
| `JITBOX_EXTRA_PACKAGES` | | Paquetes apt extra para la imagen, como `postgresql-client-16`. |
| `JITBOX_RUNNER_IMAGE` | fijada en `image/Dockerfile` | Sustitución de la imagen base, como `ghcr.io/actions/actions-runner:2.340.0`. |
| `JITBOX_IMAGE` | `jitbox-runner:local` | Etiqueta de la imagen que construye jitbox. |
| `JITBOX_STATE` | `~/.jitbox` | Logs. Una ruta absoluta, o que empiece por `~/`. |

## Dimensionado

Los valores por defecto (2 CPUs y 6 GB por instancia) se acercan a `ubuntu-latest` en un repositorio privado (2 CPUs y 8 GB). Con ellos, una suite de Jest se ejecuta en un único worker, como en GitHub. Dos instancias caben en un Mac de 10 núcleos con Docker Desktop configurado con 14 GB o más. Con ellas, dos pipelines completos corren a la vez y el Mac se queda con 6 CPUs para él.

En un Mac de Apple silicon con 10 núcleos, un pipeline completo (tests de TypeScript más un stack local de Postgres arrancado dentro del job) tardó **6 minutos con 4 CPUs, frente a 11 en `ubuntu-latest`**. Los números en que se basan los valores por defecto, incluido por qué no 3 ni 6 CPUs, están en [docs/sizing.md](docs/sizing.md).

Si un test pasa en GitHub pero da timeout en jitbox, mira primero la carga de tu Mac (`uptime`). Agentes, simuladores, Gradle u otros contenedores compiten por los mismos núcleos. No subas los timeouts de los tests para ocultar el problema.

## Mantener el runner actualizado

GitHub deja de enviar jobs a un runner que se quede más de 63 días por detrás de la última versión de `actions/runner`, o menos días tras una versión de seguridad crítica. Los runners registrados con la API JIT vienen con la actualización automática apagada: la configuración que genera GitHub lleva `DisableUpdate` (se ve en `/home/runner/.runner` con el runner 2.338). Es lo adecuado para contenedores de un solo uso, que si no descargarían cada actualización y la tirarían. Cada versión de jitbox fija la última imagen del runner por digest. `jitbox check-update` (también incluido en `jitbox doctor`) te indica cuándo actualizar:

```sh
brew upgrade jitbox && jitbox stop && jitbox start
```

## Equivalencia con `ubuntu-latest`

La imagen añade lo que `ubuntu-latest` ofrece y la imagen oficial del runner no tiene: `iptables` para la red de Docker, `libatomic1` para Node en arm64, `zstd` (para que `actions/cache` comprima igual), `xz`, el locale `C.UTF-8` y un límite de 65536 archivos abiertos. Lo que sigue siendo distinto, sobre todo la arquitectura de CPU y la versión de Ubuntu, está en [docs/parity.md](docs/parity.md).

Para comparar entornos cuando un job se comporta distinto en GitHub y en jitbox, añade la acción `env-report` como primer paso. Registra el SO, las CPUs, la memoria, el locale, la zona horaria, el sistema de archivos y las versiones de las herramientas, y puede fallar si hay diferencias. Las comprobaciones leen las propias variables, y tanto `ubuntu-latest` como jitbox dejan `LC_ALL` y `TZ` sin definir, así que defínelas en el job:

```yaml
jobs:
  test:
    runs-on: [self-hosted, jitbox]
    # env-report comprueba estas variables; no las define.
    env:
      LANG: C.UTF-8
      LC_ALL: C.UTF-8
      TZ: UTC
    steps:
      - uses: danielcaceresinvest/jitbox/env-report@v0.1.0
        with:
          require-locale: C.UTF-8
          require-timezone: UTC
          require-case-sensitive: 'true'
```

## Enrutamiento entre runners de GitHub y jitbox

[examples/route](examples/route) muestra una forma de enviar cada pull request al runner adecuado. Las rutas sensibles y los pull requests con un label van a runners alojados en GitHub. Todo va a jitbox cuando se agotan tus minutos alojados (una variable de repositorio). Reparte por coste y confianza, no por seguridad: los pull requests de forks se mantienen fuera de tus runners con los ajustes del repositorio ([docs/security.md](docs/security.md)).

## Limitaciones

- **Un repositorio por instalación.** Los runners a nivel de organización todavía no están soportados.
- **La arquitectura es distinta.** En Apple silicon, los jobs se ejecutan en linux/arm64, mientras que `ubuntu-latest` es x86-64. La emulación de Docker Desktop ejecuta binarios estáticos x86-64, pero no dinámicos. Las compilaciones nativas de Android, por ejemplo, necesitan herramientas SDK x86-64.
- **Sin jobs de macOS.** jitbox ejecuta contenedores Linux. Para jobs de macOS, mira herramientas basadas en VM como [Tart](https://tart.run).
- **Un job que se está ejecutando cuando el Mac entra en reposo se pierde.** GitHub lo marca como fallido, y tú lo vuelves a ejecutar. Con la tapa cerrada, el Mac entra en reposo a menos que tenga alimentación externa y una pantalla.

## Proyectos relacionados

- [myoung34/docker-github-actions-runner](https://github.com/myoung34/docker-github-actions-runner) es una imagen de runner muy usada. Su configuración típica monta el socket de Docker del host, mientras que jitbox ejecuta Docker dentro de cada contenedor.
- [actions-runner-controller](https://github.com/actions/actions-runner-controller) es el autoescalador de GitHub para Kubernetes.
- [Tart](https://tart.run) ejecuta VMs de macOS y Linux en Apple silicon.

jitbox es para una sola máquina, sin Kubernetes y sin VMs que gestionar.

## Licencia

[MIT](LICENSE) © 2026 Daniel Cáceres Martínez

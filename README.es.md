# jitbox

**Runners de GitHub Actions limpios y de un solo uso en tu propia máquina.** Un comando, un contenedor de Docker nuevo por job y nada que limpiar después.

[![ci](https://github.com/danielcaceresinvest/jitbox/actions/workflows/ci.yml/badge.svg)](https://github.com/danielcaceresinvest/jitbox/actions/workflows/ci.yml)
[![license: MIT-NC](https://img.shields.io/badge/license-MIT--NC-blue.svg)](LICENSE)
![macOS: supported](https://img.shields.io/badge/macOS-supported-brightgreen.svg)
![Linux: experimental](https://img.shields.io/badge/Linux-experimental-orange.svg)
![Windows (WSL 2): experimental](https://img.shields.io/badge/Windows%20%28WSL%202%29-experimental-orange.svg)

[English](README.md) · [Plataformas](docs/platforms.md) · [Seguridad](docs/security.md) · [Contribuir](CONTRIBUTING.md) (los tres últimos, en inglés)

jitbox convierte un Mac con Docker Desktop en un grupo de runners para tus repositorios **privados**. Cada job obtiene un contenedor nuevo con su propio daemon de Docker dentro. Cuando el job termina, el contenedor se elimina, igual que en un runner alojado en GitHub.

> [!WARNING]
> Un runner self-hosted ejecuta el código de tus workflows en tu máquina, en un contenedor **privilegiado**. Usa jitbox solo con repositorios privados cuyo código sea de confianza. jitbox rechaza repositorios públicos. Lee [docs/security.md](docs/security.md) (en inglés) antes de empezar.

## Por qué jitbox

- **Se te acabaron los minutos de los runners alojados en GitHub**, o tus tests corren más rápido en tu portátil que en 2 CPUs compartidas. Un pipeline completo tardó [6 minutos en vez de 11](docs/sizing.md).
- **Quieres una máquina limpia para cada job.** Ni cachés, ni imágenes de Docker, ni procesos sobrantes pasan de un job al siguiente.
- **Tus jobs usan Docker.** `docker compose up`, `supabase start` y Testcontainers funcionan igual que en `ubuntu-latest`.

| | Alojado en GitHub | Runner self-hosted clásico | jitbox |
|---|---|---|---|
| Se ejecuta en | La VM de GitHub | Tu máquina | Tu máquina |
| Limpio en cada job | Sí | No, salvo que lo montes tú | Sí |
| Docker en el job | El de la VM | El de tu máquina | Su propio daemon, dentro del contenedor |
| Credencial del runner | Cosa de GitHub | Se queda en disco | Vale para un job y se elimina con el contenedor |
| Repositorios públicos | Sí | GitHub lo desaconseja | Rechazados |

## Inicio rápido

Necesitas:

- macOS con [Docker Desktop](https://www.docker.com/products/docker-desktop/) en marcha. Para Linux y Windows, mira [Plataformas](#plataformas).
- [GitHub CLI](https://cli.github.com) (`gh`) con una sesión que sea **admin** del repositorio. GitHub exige ser admin para registrar runners. Basta con un token de grano fino con *Administration: Read and write* en ese único repositorio, exportado como `GH_TOKEN`.

**1. Instala**

```sh
brew install danielcaceresinvest/tap/jitbox
```

O desde el código fuente:

```sh
git clone https://github.com/danielcaceresinvest/jitbox.git
ln -s "$PWD/jitbox/bin/jitbox" /usr/local/bin/jitbox   # o en cualquier carpeta de tu PATH
```

**2. Apunta a un repositorio privado y comprueba la instalación**

```sh
mkdir -p ~/.config/jitbox
echo 'JITBOX_REPO=tu-usuario/tu-repo-privado' >> ~/.config/jitbox/config
jitbox doctor
```

```console
$ jitbox doctor
jitbox 0.1.1 (config file: /Users/tu-usuario/.config/jitbox/config)
  ok    macOS
  ok    Docker answers: 10 CPUs, 13 GB, aarch64
  ok    CPUs: 4 of 10 for jitbox
  ok    memory: 2 x 3g
  ok    gh has a session
  ok    tu-usuario/tu-repo-privado is private
  ok    your gh session is admin on the repository (needed to register runners)
  ok    actions-runner 2.339.1 is the latest release.
```

**3. Arráncalo**

```sh
jitbox start      # construye la imagen y arranca el supervisor
jitbox status     # supervisores, contenedores y runners en GitHub
```

**4. Úsalo en un workflow**

```yaml
jobs:
  test:
    runs-on: [self-hosted, linux, jitbox]
    steps:
      - uses: actions/checkout@v7
      - run: docker compose up -d && npm test
```

Para detenerlo, ejecuta `jitbox stop`. Para probar una máquina nueva con un workflow ya hecho, copia [examples/smoke/e2e.yml](examples/smoke/e2e.yml).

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

## Plataformas

| Plataforma | Estado | Cómo arrancarlo |
|---|---|---|
| macOS con Docker Desktop | Soportado, probado con jobs reales en Apple silicon | `jitbox start` |
| Linux con Docker Engine | Experimental, todavía sin jobs reales | `jitbox start` |
| Windows con WSL 2 y Docker Desktop | Experimental, jobs reales en un PC con Windows 11 | `jitbox run` |

Los jobs son siempre de Linux. En [docs/platforms.md](docs/platforms.md) están la instalación y lo que falta. **¿Tienes una máquina con Linux o Windows? [Ayuda a probarlo](CONTRIBUTING.md).**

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

Todos los runners de jitbox llevan las etiquetas `self-hosted`, `linux`, su arquitectura (`arm64` en Apple silicon, `x64` en Intel), `jitbox` y `jitbox-<name>`, donde `<name>` identifica la máquina. Cambia las cuatro primeras con `JITBOX_LABELS`.

Los ajustes vienen de variables de entorno o del archivo `~/.config/jitbox/config` (`$XDG_CONFIG_HOME/jitbox/config` si la defines), en líneas `KEY=value`. El entorno tiene prioridad. El archivo se lee, nunca se ejecuta. `JITBOX_CONFIG` apunta a otro archivo. Haz `jitbox stop` antes de cambiar `JITBOX_NAME` o `JITBOX_STATE`: `stop` encuentra los supervisores por su nombre.

| Variable | Valor por defecto | Significado |
|---|---|---|
| `JITBOX_REPO` | (obligatorio) | `owner/repo`. Debe ser privado o interno. |
| `JITBOX_INSTANCES` | `1` | Instancias que arranca `start`. Cada una atiende un job a la vez. Como máximo 8. |
| `JITBOX_CPUS_PER_INSTANCE` | `2` | CPUs fijadas por instancia: la instancia 1 usa 0-1, la 2 usa 2-3, y así sucesivamente. |
| `JITBOX_MEMORY` | `6g` | Límite de memoria por contenedor, incluidos los contenedores que el job arranca dentro. Sin swap. |
| `JITBOX_EXTRA_PACKAGES` | | Paquetes apt extra para la imagen, como `postgresql-client-16`. |

<details>
<summary>El resto de los ajustes</summary>

| Variable | Valor por defecto | Significado |
|---|---|---|
| `JITBOX_CPUS_<N>` | | Conjunto de CPUs explícito para la instancia N, como `4-5` o `0,2`. |
| `JITBOX_PIDS` | `32768` | Límite de procesos por contenedor, para que un job descontrolado no agote la VM de Docker. |
| `JITBOX_RESERVED_PORTS` | | Puertos que se deben mantener fuera del rango efímero del contenedor, como `54320-54329` para Supabase. |
| `JITBOX_SHM_SIZE` | 64m de Docker | Tamaño de `/dev/shm`, como `2g` para tests de navegador. |
| `JITBOX_LABELS` | `self-hosted linux <arch> jitbox` | Etiquetas del runner. `jitbox-<name>` se añade siempre. |
| `JITBOX_NAME` | `LocalHostName` en macOS; si no, el nombre corto del host | Identifica esta máquina en los nombres de contenedores y runners (minúsculas, dígitos, guiones, hasta 20 caracteres; un nombre de host más largo se corta y lleva un hash corto). Tiene que ser único por máquina, y por repositorio en una misma máquina. |
| `JITBOX_RUNNER_GROUP_ID` | `1` | Grupo de runners (1 es el grupo por defecto). |
| `JITBOX_RUNNER_IMAGE` | fijada en `image/Dockerfile` | Sustitución de la imagen base, como `ghcr.io/actions/actions-runner:2.340.0`. |
| `JITBOX_IMAGE` | `jitbox-runner:local` | Etiqueta de la imagen que construye jitbox. |
| `JITBOX_STATE` | `~/.jitbox` | Logs. Una ruta absoluta, o que empiece por `~/`. |

</details>

## Dimensionado

Los valores por defecto (2 CPUs y 6 GB por instancia) se acercan a `ubuntu-latest` en un repositorio privado (2 CPUs y 8 GB). Con ellos, una suite de Jest se ejecuta en un único worker, como en GitHub. Dos instancias caben en un Mac de 10 núcleos con Docker Desktop configurado con 14 GB o más. Con ellas, dos pipelines completos corren a la vez y el Mac se queda con 6 CPUs para él.

En un Mac de Apple silicon con 10 núcleos, un pipeline completo (tests de TypeScript más un stack local de Postgres arrancado dentro del job) tardó **6 minutos con 4 CPUs, frente a 11 en `ubuntu-latest`**. Los números en que se basan los valores por defecto, incluido por qué no 3 ni 6 CPUs, están en [docs/sizing.md](docs/sizing.md).

Si un test pasa en GitHub pero da timeout en jitbox, mira primero la carga de tu Mac (`uptime`). Agentes, simuladores, Gradle u otros contenedores compiten por los mismos núcleos. No subas los timeouts de los tests para ocultar el problema.

## Mantener el runner actualizado

GitHub deja de enviar jobs a un runner que se quede más de 63 días por detrás de la última versión de `actions/runner`, o menos días tras una versión de seguridad crítica. Los runners registrados con la API JIT vienen con la actualización automática apagada: la configuración que genera GitHub lleva `DisableUpdate` (se ve en `/home/runner/.runner` con el runner 2.338). Es lo adecuado para contenedores de un solo uso, que si no descargarían cada actualización y la tirarían. Cada versión de jitbox fija la última imagen del runner por digest. `jitbox check-update` (también incluido en `jitbox doctor`) te indica cuándo actualizar:

```sh
brew upgrade jitbox     # desde el código: git -C ruta/a/jitbox pull
jitbox stop && jitbox start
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
      - uses: danielcaceresinvest/jitbox/env-report@v0.1.1
        with:
          require-locale: C.UTF-8
          require-timezone: UTC
          require-case-sensitive: 'true'
```

## Enrutamiento entre runners de GitHub y jitbox

[examples/route](examples/route) muestra una forma de enviar cada pull request al runner adecuado. Las rutas sensibles y los pull requests con un label van a runners alojados en GitHub. Todo va a jitbox cuando se agotan tus minutos alojados (una variable de repositorio). Reparte por coste y confianza, no por seguridad: los pull requests de forks se mantienen fuera de tus runners con los ajustes del repositorio ([docs/security.md](docs/security.md)).

## Solución de problemas

Empieza por `jitbox doctor`. Comprueba Docker, `gh`, el repositorio y el dimensionado.

| Síntoma | Qué mirar |
|---|---|
| El job se queda en cola | `jitbox status` tiene que mostrar un runner en GitHub `online` y con `busy=false`. Tiene que llevar **todas** las etiquetas de `runs-on` y servir a ese repositorio. |
| `GitHub did not return a JIT configuration` | Tu sesión de `gh` no es admin del repositorio. |
| `start` rechaza el repositorio | Es público. jitbox solo sirve a privados e internos. |
| El job falló después de que la máquina entrara en reposo | El job se ha perdido. Vuelve a ejecutarlo desde GitHub. |
| Un test da timeout solo en jitbox | Seguramente tu máquina está ocupada. Mira [Dimensionado](#dimensionado). |

## Limitaciones

- **Un repositorio por instalación.** Los runners a nivel de organización todavía no están soportados.
- **La arquitectura es distinta.** En Apple silicon, los jobs se ejecutan en linux/arm64, mientras que `ubuntu-latest` es x86-64. La emulación de Docker Desktop ejecuta binarios estáticos x86-64, pero no dinámicos. Las compilaciones nativas de Android, por ejemplo, necesitan herramientas SDK x86-64.
- **Sin jobs de macOS.** jitbox ejecuta contenedores Linux. Para jobs de macOS, mira herramientas basadas en VM como [Tart](https://tart.run).
- **Un job que se está ejecutando cuando el Mac entra en reposo se pierde.** GitHub lo marca como fallido, y tú lo vuelves a ejecutar. Con la tapa cerrada, el Mac entra en reposo a menos que tenga alimentación externa y una pantalla.

## Contribuir

Se agradecen los avisos de errores, las pruebas en otras plataformas y los pull requests. [CONTRIBUTING.md](CONTRIBUTING.md) (en inglés) explica cómo probar una máquina y cómo ejecutar los tests, y los [issues abiertos](https://github.com/danielcaceresinvest/jitbox/issues) dicen qué hace falta. Avisa de los problemas de seguridad [en privado](SECURITY.md).

## Proyectos relacionados

- [myoung34/docker-github-actions-runner](https://github.com/myoung34/docker-github-actions-runner) es una imagen de runner muy usada. Su configuración típica monta el socket de Docker del host, mientras que jitbox ejecuta Docker dentro de cada contenedor.
- [actions-runner-controller](https://github.com/actions/actions-runner-controller) es el autoescalador de GitHub para Kubernetes.
- [Tart](https://tart.run) ejecuta VMs de macOS y Linux en Apple silicon.

jitbox es para una sola máquina, sin Kubernetes y sin VMs que gestionar.

## Licencia

[MIT-NC](LICENSE) (en inglés) © 2026 Daniel Cáceres Martínez

Gratis para uso no comercial: proyectos personales, estudio, docencia, investigación y pruebas. El uso comercial, incluida la CI de una empresa o de un cliente que paga, necesita permiso por escrito. Para pedirlo, abre un issue.

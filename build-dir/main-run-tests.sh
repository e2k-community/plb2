#!/bin/bash

# ---------------------------------------------------
# Cловарь языков
# Собираемые через make языки. Компилятор задается параметрами make (make_flags: CC, FC,
# JAVAC, RUSTC) или Makefile шаблона; здесь он указан для справки и для проверки, если
# в Makefile компилятор вписан прямо в команду (как go в src/go)
declare -A compilers=(
    # Имена языков без версии, одни для всех платформ: компилятор ищется в PATH, найденная
    # версия видна в --check и записывается в результаты. c-lcc-X и fortran-lcc-X (Эльбрус)
    # скрипт добавляет сам по найденным версиям lcc, см. ниже
    ["c-gcc"]="gcc"
    ["c-clang"]="clang"
    ["fortran-gcc"]="gfortran"
    ["go"]="go"
    # Go через gccgo: тесты из src/go, Makefile оригинала вызывает "go build", а go с флагом
    # -compiler=gccgo (передается через GOFLAGS, см. make_flags) компилирует gccgo. Нужны и go, и gccgo
    ["gccgo"]="gccgo"
    ["rust"]="rustc"
    # Java: версия в имени, потому что несколько JDK стоят рядом и меряются по отдельности.
    # JDK своей версии скрипт ищет по известным путям (Эльбрус от МЦСТ, пакеты дистрибутива,
    # Eclipse Temurin), см. ниже
    ["java-8"]="javac"
    ["java-11"]="javac"
    ["java-21"]="javac"
    ["csharp"]="dotnet"
    ["d-ldc"]="ldc2"
    ["ocaml"]="ocamlopt"
    ["swift"]="swiftc"
    # Zig: код в src/zig написан под Zig 0.11, как в оригинале; новые версии его не собирают
    ["zig-0.11"]="zig"
    ["cl-sbcl"]="sbcl"
    ["crystal"]="crystal"
    ["dart"]="dart"
    ["mojo"]="mojo"
    ["nim"]="nim"
    ["v"]="v"
)

# Не прогоняются: vala. Конкретную версию компилятора можно добавить отдельным языком:
# src_of="c", make_flags="CC=clang-19" и т.д.

# Интерпретируемые языки (ищутся в PATH)
declare -A interpreters=(
    ["python"]="python3"
    ["perl"]="perl"
    ["ruby"]="ruby"
    ["php"]="php"
    ["nodejs"]="node"
    ["luajit"]="luajit"
    ["gjs"]="gjs"
    # как в src/scheme/run.sh оригинала
    ["scheme"]="scheme --optimize-level 3 --program"
    ["elixir"]="elixir"
    ["julia"]="julia"
    # ROOT (CERN): тесты из src/root — макросы для интерпретатора cling, каждый определяет
    # функцию с именем файла; -l без заставки, -b без графики, -q выход после макроса.
    # В оригинальном plb2 ROOT нет, тесты добавлены нами
    ["root"]="root -l -b -q"
)

# Расширение файлов с тестами для интерпретируемых языков
declare -A script_ext=(
    ["python"]="py"
    ["perl"]="pl"
    ["ruby"]="rb"
    ["php"]="php"
    ["nodejs"]="js"
    ["luajit"]="lua"
    ["gjs"]="js"
    ["scheme"]="scm"
    ["elixir"]="exs"
    ["julia"]="jl"
    ["root"]="C"
)

# Языки с версией в имени: регулярное выражение для первой строки вывода версии.
# Если установлена другая версия, язык пропускается, чтобы результаты не записались
# под чужим именем
declare -A versions=(
    ["java-8"]='version "1\.8\.'
    ["java-11"]='version "11[.-]'           # JDK от МЦСТ: version "21-Unipro"
    ["java-21"]='version "21[.-]'
    ["zig-0.11"]="^0\.11\."
)

# Языки без своего каталога в src: тесты берутся из каталога-шаблона (базовые каталоги
# plb2), компилятор при необходимости задается параметрами make. Перед сборкой шаблон
# копируется в build-dir/work/<язык>, поэтому каталоги-копии в src не нужны
# (с --keep-work рабочие каталоги остаются после прогона)
declare -A src_of=(
    ["c-gcc"]="c"
    ["c-clang"]="c"
    ["fortran-gcc"]="fortran"
    ["java-8"]="java"
    ["java-11"]="java"
    ["java-21"]="java"
    ["d-ldc"]="d"
    ["gccgo"]="go"
    ["zig-0.11"]="zig"
    ["cl-sbcl"]="cl"
    ["nodejs"]="javascript"
    ["gjs"]="javascript"
    ["luajit"]="lua"
)
# Параметры make для языка (переопределяют переменные Makefile шаблона).
# Для java-* (JAVAC, JAVA) и csharp (DOTNET_ROOT, CSFLAGS) их скрипт подставляет сам
declare -A make_flags=(
    ["c-gcc"]="CC=gcc"
    ["c-clang"]="CC=clang"
    ["fortran-gcc"]="FC=gfortran"
    ["rust"]="RUSTC=rustc"
    ["d-ldc"]="LDC=ldc2"
    # Переменные из командной строки make попадают в окружение команд сборки, так что go build
    # получит GOFLAGS; оптимизацию gccgo оставляем по умолчанию для go build
    ["gccgo"]="GOFLAGS=-compiler=gccgo"
    ["ocaml"]="OCAML=ocamlopt"
    ["swift"]="SWIFTC=swiftc"
    ["zig-0.11"]="ZIG=zig"
    ["cl-sbcl"]="LISP=sbcl"
)

# Пакеты для --install и --repos на системах с dnf (CentOS 10, CollabOS и др.). На CentOS 10
# luajit, gnuplot, ldc, chez-scheme и swift-lang — из EPEL, ocaml — из CRB. Если в репозиториях
# ОС пакет называется иначе, --repos покажет «нет в репозиториях» — поправьте имя здесь.
# lcc, Zig 0.11 и языки без пакета ставятся вручную
declare -A packages=(
    ["c-gcc"]="gcc"
    ["c-clang"]="clang"
    ["fortran-gcc"]="gcc-gfortran"
    ["go"]="golang"
    ["rust"]="rust"
    ["java-8"]="java-1.8.0-openjdk-devel"
    ["java-11"]="java-11-openjdk-devel"
    ["java-21"]="java-21-openjdk-devel"
    ["csharp"]="dotnet-sdk-8.0"
    ["d-ldc"]="ldc"
    ["ocaml"]="ocaml"
    ["swift"]="swift-lang"
    ["python"]="python3"
    ["perl"]="perl-interpreter"
    ["ruby"]="ruby"
    ["php"]="php-cli"
    ["nodejs"]="nodejs"
    ["luajit"]="luajit"
    ["gjs"]="gjs"
    ["scheme"]="chez-scheme"
    ["root"]="root"
)
# Без этого скрипты не работают (jq, make) или не строят графики (gnuplot)
tool_packages=( jq make gnuplot )

# Те же пакеты на системах с apt (Debian, Ubuntu, Astra, Loongnix и др.): имена другие
declare -A apt_packages=(
    ["c-gcc"]="gcc"
    ["c-clang"]="clang"
    ["fortran-gcc"]="gfortran"
    ["go"]="golang-go"
    ["rust"]="rustc"
    ["java-8"]="openjdk-8-jdk"
    ["java-11"]="openjdk-11-jdk"
    ["java-21"]="openjdk-21-jdk"
    ["csharp"]="dotnet-sdk-8.0"
    ["d-ldc"]="ldc"
    ["ocaml"]="ocaml-nox"
    ["cl-sbcl"]="sbcl"
    ["nim"]="nim"
    ["python"]="python3"
    ["perl"]="perl"
    ["ruby"]="ruby"
    ["php"]="php-cli"
    ["nodejs"]="nodejs"
    ["luajit"]="luajit"
    ["gjs"]="gjs"
    ["scheme"]="chezscheme"
    ["elixir"]="elixir"
)
apt_tool_packages=( jq make gnuplot )

# То что затащить не получилось на Эльбрус: dart, mojo

# ---------------------------------------------------
# Конфиги

#Кол-во итераций выполнений теста
iteration=10

#Ядро для --single-core; пусто — последнее из доступных (на ядро 0 обычно приходится
#больше прерываний)
pin_cpu=""

#Сколько секунд ждать ответа репозиториев (dnf repoquery / apt-cache) в --repos,
#--install и предложении установить недостающее. Сообщения dnf (например, что он ждет
#другой процесс dnf или качает метаданные) видны на экране, тайм-аут — от настоящего зависания
repo_timeout=600

#Какие языки прогонять на каждой платформе (по uname -m). Имена одни для всех платформ
#Lua на всех платформах — только LuaJIT: тесты из src/lua написаны под LuaJIT (модуль bit),
#обычного Lua в оригинальном plb2 нет
#x86: все языки из src оригинала
x86_64_dirs=(
    c-gcc c-clang fortran-gcc go java-21 rust csharp d-ldc ocaml swift
    python perl ruby php nodejs luajit gjs scheme
    # нет в оригинальном plb2, тесты из src/root добавлены нами
    root
    # нет в репозиториях CentOS 10 (zig 0.11 — нужной оригиналу версии), ставятся вручную
    zig-0.11 cl-sbcl crystal dart elixir julia mojo nim v
)
#LoongArch (la64, uname -m = loongarch64): тот же набор языков, что и для x86
loongarch64_dirs=( "${x86_64_dirs[@]}" )
#Эльбрус: lcc всех найденных версий (см. ниже) плюс языки, которые есть в репозиториях
#CollabOS 2 (по --repos от 11.11.2026). gcc и gfortran на Эльбрусе — обертки над lcc, поэтому
#c-gcc и fortran-gcc не прогоняются (они повторили бы c-lcc). Java 8 и 11 и LuaJIT в репозиториях
#нет; если они стоят, их можно добавить сюда (java-8 java-11 luajit) — скрипт найдет их сам
e2k_dirs=(
    c-clang go gccgo java-21 rust
    python perl ruby php nodejs gjs root
)

#lcc: каждая установленная версия — отдельный язык c-lcc-<версия> и fortran-lcc-<версия>.
#Версии ищутся в /opt/mcst/lcc-home/<версия> (так ставит МЦСТ) и в старой раскладке
#/opt/lcc-<версия>; компилятор передается в make прямым путем (CC=.../bin/lcc,
#FC=.../bin/gfortran — gcc-совместимая обертка lcc), поэтому alternatives не нужен
lcc_homes=() lcc_dirs=()
for home in /opt/mcst/lcc-home/*/ /opt/lcc-*/; do
    [[ -x "${home}bin/lcc" ]] && lcc_homes+=("${home%/}")
done
for home in "${lcc_homes[@]}"; do
    v="${home##*/}" v="${v#lcc-}"
    compilers[c-lcc-$v]="$home/bin/lcc"
    src_of[c-lcc-$v]="c"
    make_flags[c-lcc-$v]="CC=$home/bin/lcc"
    compilers[fortran-lcc-$v]="$home/bin/gfortran"
    src_of[fortran-lcc-$v]="fortran"
    make_flags[fortran-lcc-$v]="FC=$home/bin/gfortran"
    lcc_dirs+=( "c-lcc-$v" "fortran-lcc-$v" )
done
#Если lcc не найден ни одной версии, --check так и скажет
if (( ${#lcc_homes[@]} == 0 )); then
    compilers[c-lcc]="/opt/mcst/lcc-home/ВЕРСИЯ/bin/lcc" src_of[c-lcc]="c" make_flags[c-lcc]="CC=/opt/mcst/lcc-home/ВЕРСИЯ/bin/lcc"
    compilers[fortran-lcc]="/opt/mcst/lcc-home/ВЕРСИЯ/bin/gfortran" src_of[fortran-lcc]="fortran" make_flags[fortran-lcc]="FC=/opt/mcst/lcc-home/ВЕРСИЯ/bin/gfortran"
    lcc_dirs=( c-lcc fortran-lcc )
fi
e2k_dirs+=( "${lcc_dirs[@]}" )

#Набор тестов
tests=( "matmul" "bedcov" "nqueen" "sudoku")
#tests=( "bedcov")

#С флагом --check только проверяем окружение, тесты не запускаем
#С флагом --dry-run еще и показываем, какие тесты и какой командой запустились бы,
#но ничего не собираем и не запускаем
#С флагом --install ставим через dnf языки набора платформы и затем проверяем окружение
#С флагом --repos (dnf или apt) только показываем, какие версии языков есть в подключенных репозиториях
#системы (в т.ч. локальных репозиториях своей ОС), и сохраняем это в results/
#Флаг --single-core (вместе с прогоном или --dry-run): каждый тест привязывается к одному
#ядру через taskset, среды выполнения получают флаги против фоновых потоков
#Опция --iterations N (или -n N): сколько раз запускать каждый тест вместо iteration,
#например 1 для отладки
#Флаг --isolate (вместе с прогоном; включает --single-core): на время прогона ядро отдается
#только тестам — остальные процессы (cgroups v2 через systemd) и прерывания уводятся на другие
#ядра, после прогона все возвращается. Нужны sudo, systemd и cgroups v2 с cpuset
#Опция --only <язык>[,<язык>...] (или --only=...): прогнать только эти языки, например
#--only root или --only c-clang,rust; работает со всеми режимами. Язык может быть и не из
#набора платформы или local.conf — достаточно, чтобы он был описан в словарях скрипта
#Флаг --keep-work (вместе с прогоном): не удалять рабочие каталоги языков work/<язык>
#после прогона — в них остаются исходники и собранные тесты для ручного запуска
check_only=0
dry_run=0
install=0
repos=0
single_core=0
isolate=0
keep_work=0
only=""
usage="Использование: $0 [--check | --dry-run | --install | --repos] [--single-core | --isolate] [--keep-work] [--iterations N] [--only язык,...]"
orig_args=("$@")
mode=""
while (( $# )); do
    case "$1" in
        --check|--dry-run|--install|--repos)
            [[ -z "$mode" ]] || { echo "$usage"; exit 1; }
            mode="$1"
            ;;
        --single-core) single_core=1 ;;
        --isolate) isolate=1; single_core=1 ;;
        --keep-work) keep_work=1 ;;
        --only)
            [[ -n "$2" && "$2" != --* ]] || { echo "Ошибка: после --only нужен список языков через запятую"; exit 1; }
            only="$2"
            shift
            ;;
        --only=*) only="${1#*=}" ;;
        --iterations|-n)
            [[ "$2" =~ ^[1-9][0-9]*$ ]] || { echo "Ошибка: после $1 нужно число повторов не меньше 1"; exit 1; }
            iteration="$2"
            shift
            ;;
        --iterations=*)
            [[ "${1#*=}" =~ ^[1-9][0-9]*$ ]] || { echo "Ошибка: --iterations: нужно число повторов не меньше 1"; exit 1; }
            iteration="${1#*=}"
            ;;
        *) echo "$usage"; exit 1 ;;
    esac
    shift
done
case "$mode" in
    --check) check_only=1 ;;
    --dry-run) dry_run=1 ;;
    --install) install=1; check_only=1 ;;
    --repos) repos=1 ;;
esac

#Пакетный менеджер: apt на системах семейства Debian, иначе dnf. Можно задать явно:
#PLB_PKG_MANAGER=apt|dnf ./main-run-tests.sh ...
if [[ -n "$PLB_PKG_MANAGER" ]]; then
    pkg_manager="$PLB_PKG_MANAGER"
elif [[ -f /etc/debian_version ]] && command -v apt-get > /dev/null; then
    pkg_manager=apt
elif command -v dnf > /dev/null; then
    pkg_manager=dnf
elif command -v apt-get > /dev/null; then
    pkg_manager=apt
else
    pkg_manager=""
fi
if [[ "$pkg_manager" == apt ]]; then
    packages=()
    for dir in "${!apt_packages[@]}"; do packages[$dir]="${apt_packages[$dir]}"; done
    tool_packages=("${apt_tool_packages[@]}")
fi


#Каталог со скриптами (plb2/build-dir) и каталог с тестами (plb2/src);
#скрипт работает откуда бы его ни запустили
script_path="$(readlink -f "$0")"
script_dir="$(dirname "$script_path")"
src_dir="$(readlink -f "$script_dir/../src")"

#local.conf создается опцией --repos по репозиториям системы и, если он есть, заменяет
#встроенный набор языков. Чтобы вернуться к встроенному набору, удалите файл
config="$script_dir/local.conf"
local_arch="" local_dirs=()
(( repos )) || [[ ! -f "$config" ]] || . "$config"

#Выбор языков для тестов по платформе
# Сортируем, чтобы порядок языков в результатах был стабильным
arch=$(uname -m)
if (( ${#local_dirs[@]} )); then
    [[ "$local_arch" == "$arch" ]] || { echo "Ошибка: $config создан для платформы $local_arch, а эта — $arch"; exit 1; }
    platform_dirs=("${local_dirs[@]}")
    # lcc в local.conf не записывается: версии каждый раз ищутся заново (см. lcc_homes)
    [[ "$arch" == e2k* ]] && platform_dirs+=( "${lcc_dirs[@]}" )
else
    case "$arch" in
        e2k*) platform_dirs=("${e2k_dirs[@]}") ;;
        x86_64) platform_dirs=("${x86_64_dirs[@]}") ;;
        loongarch64) platform_dirs=("${loongarch64_dirs[@]}") ;;
        *) echo "Ошибка: нет набора языков для платформы $arch"; exit 1 ;;
    esac
fi
mapfile -t dirs < <(printf '%s\n' "${platform_dirs[@]}" | sort)

#--only: прогоняем только перечисленные языки — из набора платформы или любые описанные
#в словарях скрипта (например, root, если local.conf собран без него)
if [[ -n "$only" ]]; then
    IFS=, read -ra only_dirs <<< "$only"
    kept=()
    for o in "${only_dirs[@]}"; do
        if printf '%s\n' "${dirs[@]}" | grep -qxF -- "$o" || [[ -n "${compilers[$o]}${interpreters[$o]}" ]]; then
            kept+=("$o")
        else
            echo "Предупреждение: язык $o не описан в скрипте, пропускаем (набор платформы: ${dirs[*]})"
        fi
    done
    (( ${#kept[@]} )) || { echo "Ошибка: ни один язык из --only не описан в скрипте"; exit 1; }
    dirs=("${kept[@]}")
fi

#Java: JDK нужной версии ищется по известным путям, берется первый, где есть javac:
#Эльбрус (МЦСТ), пакеты дистрибутива (CentOS; в Debian и др. — с архитектурой в имени,
#например java-21-openjdk-amd64), Eclipse Temurin. Найденный JDK передается в make
#базового src/java через JAVAC и JAVA (java, которой запускаются тесты)
declare -A jdk_candidates jdk_auto  # jdk_auto: параметры make подставлены скриптом
for dir in "${dirs[@]}"; do
    [[ "$dir" =~ ^java-([0-9]+)$ && -z "${make_flags[$dir]}" ]] || continue
    v="${BASH_REMATCH[1]}"
    candidates="/usr/lib/jvm/java-$v-openjdk-e2k /usr/lib/jvm/java-$v-openjdk"
    [[ "$v" == 8 ]] && candidates+=" /usr/lib/jvm/java-1.8.0-openjdk"
    candidates+=" /usr/lib/jvm/java-$v-openjdk-* /usr/lib/jvm/temurin-$v-jdk"
    jdk="нет-JDK-$v"
    for path in $candidates; do
        [[ -x "$path/bin/javac" ]] && { jdk="$path"; break; }
    done
    jdk_candidates[$dir]="$candidates"
    jdk_auto[$dir]=1
    make_flags[$dir]="JAVAC=$jdk/bin/javac JAVA=$jdk/bin/java"
done

#C#: Makefile оригинала рассчитан на macOS (/usr/local/share/dotnet, -r osx-arm64);
#подставляем каталог найденного dotnet и его собственный RID. У .NET из репозиториев
#дистрибутива (собран из исходников) RID свой, например centos.10-x64: с чужим linux-x64
#restore пошел бы качать пакеты платформы из nuget.org и без сети висел бы на таймаутах
case "$arch" in
    x86_64) dotnet_rid=linux-x64 ;;
    aarch64) dotnet_rid=linux-arm64 ;;
    *) dotnet_rid="linux-$arch" ;;
esac
for dir in "${dirs[@]}"; do
    [[ "$dir" == csharp* && -z "${make_flags[$dir]}" ]] || continue
    dotnet_root="нет-dotnet"
    if command -v dotnet > /dev/null; then
        dotnet_root=$(dirname "$(readlink -f "$(command -v dotnet)")")
        rid=$(DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 timeout 60 dotnet --info < /dev/null 2> /dev/null \
            | awk '$1 == "RID:" { print $2; exit }')
        [[ -n "$rid" ]] && dotnet_rid=$rid
    fi
    make_flags[$dir]="DOTNET_ROOT=$dotnet_root \"CSFLAGS=-c Release -r $dotnet_rid\""
    jdk_auto[$dir]=1
done

# Пакеты языков набора платформы и служебные пакеты
wanted_packages() {
    local dir
    printf '%s\n' "${tool_packages[@]}"
    for dir in "${dirs[@]}"; do
        [[ -n "${packages[$dir]}" ]] && printf '%s\n' ${packages[$dir]}
    done
}

# Версия пакета Debian без эпохи, ревизии и суффиксов: 4:14.2.0-1ubuntu1 -> 14.2.0,
# 2:1.22~2 -> 1.22, 1.75.0+dfsg0ubuntu1-0ubuntu1 -> 1.75.0
deb_version() {
    local v="${1#*:}"
    v="${v%%-*}"
    echo "${v%%[+~]*}"
}

# repo_ver[пакет]=версия из подключенных репозиториев системы: dnf repoquery или
# apt-cache policy. Работает с любыми репозиториями, в т.ч. локальными.
# query_repos [пакет...] — по умолчанию все пакеты набора
declare -A repo_ver
query_repos() {
    local name ver list=("$@") cmd out raw status
    (( ${#list[@]} )) || list=($(wanted_packages))
    case "$pkg_manager" in
        # skip_if_unavailable: недоступный репозиторий (истек сертификат, нет сети) пропускается,
        # пакеты берутся из остальных, а не валится весь запрос
        dnf) cmd=(dnf repoquery --setopt=skip_if_unavailable=True --latest-limit=1 --qf '%{name} %{version}\n' "${list[@]}") ;;
        apt) cmd=(apt-cache policy "${list[@]}") ;;
        *) echo "Ошибка: не найден ни dnf, ни apt"; return 1 ;;
    esac

    # Без ввода (пакетный менеджер не может ждать ответа на вопрос, например об импорте
    # ключа) и с тайм-аутом от настоящего зависания
    echo "  \$ ${cmd[*]:0:$(( ${#cmd[@]} - ${#list[@]} ))} ${list[*]}" >&2
    raw=$(mktemp)
    if [[ "$pkg_manager" == dnf ]]; then
        # Сообщения dnf (ожидание другого процесса dnf, загрузка метаданных, ошибки) показываем
        # сразу, чтобы не казалось, что скрипт завис; строки-результаты "пакет версия" скрываем
        LC_ALL=C timeout "$repo_timeout" "${cmd[@]}" < /dev/null 2>&1 | tee "$raw" \
            | awk -v pkgs=" ${list[*]} " 'NF == 0 || (NF == 2 && index(pkgs, " " $1 " ")) { next }
                                          { print "    " $0; fflush() }' >&2
        status=${PIPESTATUS[0]}
    else
        # apt-cache policy не ждет блокировок и отвечает сразу; его вывод нужен только для разбора
        LC_ALL=C timeout "$repo_timeout" "${cmd[@]}" < /dev/null > "$raw" 2>&1
        status=$?
    fi
    out=$(cat "$raw")
    rm -f "$raw"
    if (( status == 124 )); then
        echo "Ошибка: $pkg_manager не ответил за $repo_timeout с. Увеличьте repo_timeout в начале скрипта" \
             "или выполните команду выше вручную, чтобы увидеть причину." >&2
        return 1
    fi
    if (( status != 0 )); then
        echo "Предупреждение: $pkg_manager завершился с кодом $status" >&2
        [[ "$pkg_manager" == apt ]] && grep -E '^(E|W):' <<< "$out" | head -5 | sed 's/^/    /' >&2
    fi

    case "$pkg_manager" in
        dnf)
            while read -r name ver; do
                [[ -n "$name" ]] && repo_ver[$name]=$ver
            done <<< "$out"
            ;;
        apt)
            while read -r name ver; do
                [[ -n "$name" ]] && repo_ver[$name]=$(deb_version "$ver")
            done < <(awk '/^[^ ].*:$/ { p = substr($0, 1, length($0) - 1) }
                          /^  Candidate:/ && $2 != "(none)" { print p, $2 }' <<< "$out")
            ;;
    esac

    # Пакетный менеджер упал и ничего не вернул: это сбой репозиториев, а не отсутствие пакетов
    if (( status != 0 )); then
        for name in "${list[@]}"; do [[ -n "${repo_ver[$name]}" ]] && return 0; done
        echo "Ошибка: не удалось опросить репозитории (см. сообщения $pkg_manager выше), список пакетов неизвестен" >&2
        return 1
    fi
}

# Установленная версия пакета или "-"
installed_version() {
    local v
    case "$pkg_manager" in
        # rpm пишет "package ... is not installed" в обычный вывод, поэтому смотрим на код возврата
        dnf) v=$(rpm -q --qf '%{VERSION}' "$1" 2> /dev/null) && echo "$v" || echo "-" ;;
        apt)
            v=$(dpkg-query -W -f='${db:Status-Status} ${Version}' "$1" 2> /dev/null)
            [[ "$v" == "installed "* ]] && deb_version "${v#installed }" || echo "-"
            ;;
    esac
}

. /etc/os-release 2> /dev/null

if (( repos )); then
    query_repos || exit 1
    rows=$'каталог\tпакет\tв репозиториях\tустановлено\tнужно\tстатус\tв конфиге'
    conf_dirs=() conf_body=""
    for dir in "${dirs[@]}"; do
        # lcc ищется заново при каждом запуске, в конфиг не пишется
        [[ "$dir" =~ ^(c|fortran)-lcc(-|$) ]] && continue
        pkg="${packages[$dir]:--}"
        # Нужная версия — из имени каталога: java-21 -> 21, zig-0.11 -> 0.11; у имен без версии (python) — нет
        [[ "$dir" =~ ([0-9][0-9.]*)$ ]] && need="${BASH_REMATCH[1]}" || need="-"
        if [[ "$pkg" == - ]]; then
            # Пакета для языка нет (ставится вручную, например crystal или julia):
            # язык переходит в конфиг без изменений
            avail="-" installed="-" new="$need" label="$dir" status="ставится вручную"
            rows+=$'\n'"$dir"$'\t-\t-\t-\t'"$need"$'\t'"$status"$'\t'"$label"
            conf_dirs+=("$label")
            conf_body+="# $label: ставится вручную"$'\n'
            [[ "$label" != "${src_of[$dir]:-$dir}" ]] && conf_body+="src_of[$label]='${src_of[$dir]:-$dir}'"$'\n'
            [[ -n "${make_flags[$dir]}" && -z "${jdk_auto[$dir]}" ]] && conf_body+="make_flags[$label]='${make_flags[$dir]}'"$'\n'
            if [[ -n "${compilers[$dir]}" ]]; then
                conf_body+="compilers[$label]='${compilers[$dir]}'"$'\n'
            else
                conf_body+="interpreters[$label]='${interpreters[$dir]}'"$'\n'
                conf_body+="script_ext[$label]='${script_ext[$dir]}'"$'\n'
            fi
            [[ -n "${versions[$dir]}" ]] && conf_body+="versions[$label]='${versions[$dir]}'"$'\n'
            continue
        fi
        avail="${repo_ver[$pkg]:--}"
        installed=$(installed_version "$pkg")
        # Нет в репозиториях, но язык уже есть в системе — пакетом или в PATH (например, Rust
        # через rustup, LuaJIT, собранный вручную): оставляем в наборе, версию проверит --check.
        # Для Java по javac в PATH не понять, та ли это версия, поэтому только по пакету
        tool="${compilers[$dir]:-${interpreters[$dir]%% *}}"
        if [[ "$avail" == - && "$installed" == - ]] && { [[ "$dir" == java-* ]] || ! command -v "$tool" > /dev/null; }; then
            rows+=$'\n'"$dir"$'\t'"$pkg"$'\t-\t'"$installed"$'\t'"$need"$'\tнет в репозиториях\t-'
            conf_body+="# $dir: пакета $pkg нет в репозиториях — язык не включен"$'\n'
            continue
        fi
        if [[ "$avail" == - ]]; then
            # Есть в системе, нет в репозиториях: имя не меняется
            new="$need" label="$dir" status="есть в системе, нет в репозиториях"
        elif [[ "$need" == - ]]; then
            # Версия в имени не указана (cl-sbcl, nim): имя не меняется, версия не закрепляется
            new="-" label="$dir" status="OK"
        else
            # Версия из репозитория с тем же числом компонент, что в имени: 3.13.5 -> 3.13, 14.2.1 -> 14
            new=$(cut -d. -f1-$(( $(tr -cd . <<< "$need" | wc -c) + 1 )) <<< "$avail")
            label="${dir%"$need"}$new"
            [[ "$new" == "$need" ]] && status="OK" || status="другая версия"
        fi
        # Стоит не пакетом (rustup, сборка из исходников) — показываем, где нашелся
        [[ "$installed" == - && "$dir" != java-* ]] && command -v "$tool" > /dev/null \
            && installed="в PATH: $(command -v "$tool" | sed "s#^$HOME#~#")"
        rows+=$'\n'"$dir"$'\t'"$pkg"$'\t'"$avail"$'\t'"$installed"$'\t'"$need"$'\t'"$status"$'\t'"$label"

        # Записи для языка: те же, что у каталога-шаблона, с версией из репозитория
        conf_dirs+=("$label")
        conf_body+="# $label: $pkg $avail (установлено: $installed)"$'\n'
        [[ "$label" != "${src_of[$dir]:-$dir}" ]] && conf_body+="src_of[$label]='${src_of[$dir]:-$dir}'"$'\n'
        # Параметры JDK для java-* и dotnet для csharp не записываем: скрипт ищет их заново на каждой машине
        [[ -n "${make_flags[$dir]}" && -z "${jdk_auto[$dir]}" ]] && conf_body+="make_flags[$label]='${make_flags[$dir]}'"$'\n'
        if [[ -n "${compilers[$dir]}" ]]; then
            conf_body+="compilers[$label]='${compilers[$dir]//"$need"/"$new"}'"$'\n'
        else
            conf_body+="interpreters[$label]='${interpreters[$dir]//"$need"/"$new"}'"$'\n'
            conf_body+="script_ext[$label]='${script_ext[$dir]}'"$'\n'
        fi
        if [[ -n "${versions[$dir]}" ]]; then
            regex="${versions[$dir]//"${need//./\\.}"/"${new//./\\.}"}"
            [[ "$regex" == "${versions[$dir]}" && "$new" != "$need" ]] \
                && conf_body+="# ВНИМАНИЕ: шаблон версии не удалось обновить, поправьте versions[$label] вручную"$'\n'
            conf_body+="versions[$label]='$regex'"$'\n'
        fi
        conf_body+="packages[$label]='$pkg'"$'\n'
    done

    echo "Версии в репозиториях системы (${PRETTY_NAME:-неизвестная ОС}, платформа $arch, $pkg_manager):"
    (( ${#conf_dirs[@]} )) || { echo "  Для набора платформы $arch не заданы пакеты (словарь packages) или их нет в репозиториях"; exit 1; }
    column -t -s $'\t' <<< "$rows" | sed 's/^/  /'
    for pkg in "${tool_packages[@]}"; do
        [[ -n "${repo_ver[$pkg]}" ]] || echo "  Нет в репозиториях служебного пакета: $pkg"
    done

    [[ -f "$config" ]] && mv "$config" "$config.bak" && echo "Прежний конфиг сохранен в $config.bak"
    {
        echo "# Набор языков по репозиториям этой системы. Создан командой"
        echo "# ./main-run-tests.sh --repos $(date '+%Y-%m-%d %H:%M'), ${PRETTY_NAME:-неизвестная ОС}."
        echo "# Пока файл есть, main-run-tests.sh использует этот набор вместо встроенного."
        echo "# Удалите файл, чтобы вернуться к встроенному набору платформы."
        echo "# Имена пакетов (packages) — для $pkg_manager."
        echo
        echo "local_arch='$arch'"
        echo "local_dirs=( ${conf_dirs[*]} )"
        echo
        printf '%s' "$conf_body"
    } > "$config"
    echo "Конфиг сохранен в $config"
    exit 0
fi

# Пакеты, которых на CentOS 10 нет в базовых репозиториях, — они есть в EPEL или CRB
epel_packages=( luajit gnuplot ldc chez-scheme swift-lang ocaml )

centos10() {
    [[ "$pkg_manager" == dnf && "$ID" == centos && "${VERSION_ID%%.*}" == 10 ]]
}

# CentOS 10: EPEL (нужен для luajit и gnuplot) требует включенного репозитория CRB
enable_epel() {
    dnf repolist --enabled 2> /dev/null | grep -q '^epel ' && return
    sudo dnf install dnf-plugins-core epel-release \
        && sudo dnf config-manager --set-enabled crb \
        || { echo "Ошибка: не удалось подключить EPEL"; return 1; }
}

# apt знает о пакетах только после обновления списков
apt_update() {
    [[ "$pkg_manager" == apt ]] || return 0
    sudo apt-get update || { echo "Ошибка: не удалось обновить списки пакетов"; return 1; }
}

# install_packages <пакет...> — пакетный менеджер сам спрашивает подтверждение
install_packages() {
    echo "Установка: $*"
    case "$pkg_manager" in
        dnf) sudo dnf install --setopt=skip_if_unavailable=True "$@" ;;
        apt) sudo apt-get install "$@" ;;
    esac || { echo "Ошибка: установка не удалась"; return 1; }
}

if (( install )); then
    if centos10; then enable_epel || exit 1; fi
    apt_update || exit 1
    # Ставим только то, что есть в подключенных репозиториях: на своей ОС каких-то
    # пакетов может не быть, и пакетный менеджер отказался бы ставить весь список
    # Уже установленные пакеты не трогаем
    need=()
    for pkg in $(wanted_packages | sort -u); do
        [[ "$(installed_version "$pkg")" == - ]] && need+=("$pkg")
    done
    if (( ${#need[@]} == 0 )); then
        echo "Все пакеты набора уже установлены"
    else
        echo "Не установлены: ${need[*]}"
        query_repos "${need[@]}" || exit 1
        pkgs=() absent=()
        for pkg in "${need[@]}"; do
            [[ -n "${repo_ver[$pkg]}" ]] && pkgs+=("$pkg") || absent+=("$pkg")
        done
        (( ${#absent[@]} )) && echo "Нет в репозиториях, не ставятся: ${absent[*]}"
        if (( ${#pkgs[@]} )); then
            install_packages "${pkgs[@]}" || exit 1
        else
            echo "Ставить нечего: недостающих пакетов нет в репозиториях"
        fi
    fi
fi

for tool in jq make; do
    command -v "$tool" > /dev/null && continue
    echo "Ошибка: не найден $tool"
    [[ -n "$pkg_manager" ]] && echo "Установите: sudo $( [[ "$pkg_manager" == apt ]] && echo apt-get || echo dnf ) install jq make"
    exit 1
done

if (( single_core )); then
    command -v taskset > /dev/null || { echo "Ошибка: для --single-core нужен taskset (пакет util-linux)"; exit 1; }
    # Внутри изолированного прогона ядро уже выбрано внешним запуском
    [[ -n "$PLB_PIN_CPU" ]] && pin_cpu="$PLB_PIN_CPU"
    # Последний номер из списка доступных ядер процесса, например "0-7" -> 7
    [[ -n "$pin_cpu" ]] || pin_cpu=$(taskset -pc $$ | grep -oE '[0-9]+' | tail -1)
    taskset -c "$pin_cpu" true 2> /dev/null || { echo "Ошибка: нельзя привязаться к ядру $pin_cpu"; exit 1; }
fi

#--isolate: ядро pin_cpu на время прогона отдается только тестам. Внешний запуск уводит с него
#остальные процессы и прерывания, перезапускает скрипт в отдельном scope, которому разрешено
#только это ядро, и после прогона (в том числе при Ctrl+C) все возвращает. Внутренний запуск
#(PLB_ISOLATED=1) работает как обычный --single-core. Потоки ядра Linux, привязанные к ядрам,
#так не уводятся — для полной изоляции нужны параметры загрузки isolcpus и nohz_full
if (( isolate )) && [[ -z "$PLB_ISOLATED" ]] && (( ! check_only && ! dry_run && ! repos )); then
    for tool in sudo systemctl systemd-run setpriv; do
        command -v "$tool" > /dev/null || { echo "Ошибка: для --isolate нужен $tool"; exit 1; }
    done
    grep -qw cpuset /sys/fs/cgroup/cgroup.controllers 2> /dev/null \
        || { echo "Ошибка: для --isolate нужны cgroups v2 с контроллером cpuset (/sys/fs/cgroup/cgroup.controllers)"; exit 1; }
    # Все ядра, кроме pin_cpu: "0-7" и pin_cpu=7 -> "0-6"
    others=()
    IFS=, read -ra ranges < /sys/devices/system/cpu/online
    for r in "${ranges[@]}"; do
        for (( c = ${r%-*}; c <= ${r#*-}; c++ )); do (( c == pin_cpu )) || others+=("$c"); done
    done
    (( ${#others[@]} )) || { echo "Ошибка: для --isolate нужно хотя бы два ядра"; exit 1; }
    others_list=$(IFS=,; echo "${others[*]}")
    isolate_units=( system.slice user.slice init.scope )
    irq_saved="$script_dir/tmp/irq-affinity.saved"
    irqbalance_was_active=0

    restore_isolation() {
        trap - EXIT INT TERM
        echo "Возвращаем ядро $pin_cpu остальным процессам и прерываниям"
        for unit in "${isolate_units[@]}"; do
            echo "\$ sudo systemctl set-property --runtime $unit AllowedCPUs="
            sudo systemctl set-property --runtime "$unit" AllowedCPUs=
        done
        if [[ -s "$irq_saved" ]]; then
            sudo sh -c 'while read -r f mask; do echo "$mask" > "$f"; done 2> /dev/null' < "$irq_saved"
            rm -f "$irq_saved"
        fi
        (( irqbalance_was_active )) && { echo "\$ sudo systemctl start irqbalance"; sudo systemctl start irqbalance; }
    }
    trap restore_isolation EXIT
    trap 'exit 130' INT TERM

    echo "Изоляция ядра $pin_cpu: остальные процессы и прерывания — на ядра $others_list"
    for unit in "${isolate_units[@]}"; do
        echo "\$ sudo systemctl set-property --runtime $unit AllowedCPUs=$others_list"
        sudo systemctl set-property --runtime "$unit" AllowedCPUs="$others_list" || exit 1
    done
    # irqbalance раскидывает прерывания по всем ядрам — на время прогона останавливаем
    if systemctl is-active -q irqbalance 2> /dev/null; then
        irqbalance_was_active=1
        echo "\$ sudo systemctl stop irqbalance"
        sudo systemctl stop irqbalance
    fi
    # Прерывания: запоминаем привязку и уводим их с ядра (часть IRQ не перенастраивается — пропускаем)
    mkdir -p "$script_dir/tmp"
    echo "Прерывания переводятся на ядра $others_list (/proc/irq/*/smp_affinity_list)"
    sudo sh -c 'for f in /proc/irq/*/smp_affinity_list; do echo "$f $(cat "$f")"; echo "$1" > "$f" 2> /dev/null; done' sh "$others_list" > "$irq_saved"

    # Сам прогон — в отдельном scope вне system.slice и user.slice, с доступом только к pin_cpu.
    # sudo нужен systemd-run, тесты же запускаются от текущего пользователя (setpriv)
    echo "\$ sudo systemd-run --scope --slice=plb2 -p AllowedCPUs=$pin_cpu -- $script_path ${orig_args[*]}"
    # Окружение пользователя (PATH и др.) sudo сбрасывает — передаем его через env аргументами
    mapfile -d '' -t user_env < <(env -0)
    sudo systemd-run --quiet --scope --collect --slice=plb2 -p AllowedCPUs="$pin_cpu" -- \
        setpriv --reuid="$(id -u)" --regid="$(id -g)" --init-groups \
        env -i "${user_env[@]}" PLB_ISOLATED=1 PLB_PIN_CPU="$pin_cpu" "$script_path" "${orig_args[@]}"
    exit $?
fi


# ---------------------------------------------------
# Предварительная проверка окружения

# Есть ли программа: первое слово команды, путь или имя из PATH
have() {
    command -v "${1%% *}" > /dev/null
}

# Первая непустая строка версии программы. Lua понимает только -v, java/javac 8 — только -version,
# у go и zig — подкоманда version
tool_version() {
    local t="${1%% *}" flag="--version"
    case "$(basename "$t")" in
        lua*) flag="-v" ;;
        java*) flag="-version" ;;
        go|zig) flag="version" ;;
    esac
    # root --version запускает интерпретатор; версию ROOT печатает root-config
    if [[ "$(basename "$t")" == root ]]; then
        command -v root-config > /dev/null && root-config --version < /dev/null 2> /dev/null | sed 's/^/ROOT /' | grep -m1 . \
            || echo "ROOT (версия неизвестна: нет root-config)"
        return
    fi
    # elixir --version сначала печатает версию Erlang/OTP, нужна строка "Elixir ..."
    if [[ "$(basename "$t")" == elixir ]]; then
        "$t" $flag < /dev/null 2>&1 | grep -m1 '^Elixir'
    else
        "$t" $flag < /dev/null 2>&1 | grep -m1 .
    fi
}

# lang_dir <язык> — каталог с тестами языка (сам каталог или его шаблон из local.conf)
lang_dir() {
    echo "$src_dir/${src_of[$1]:-$1}"
}

# make_args <язык> — параметры make языка в массив margs. В make_flags значения с пробелами
# берутся в кавычки: "CSFLAGS=-c Release -r linux-x64"
make_args() {
    eval "margs=(${make_flags[$1]})"
}

# make_vars <каталог> <переменная...> — строки "ПЕРЕМЕННАЯ<TAB>происхождение<TAB>значение"
# из Makefile каталога с учетом make_flags (происхождение: file, command line, default, ...)
make_vars() {
    local dir="$1" margs; shift
    make_args "$dir"
    make -s -C "$(lang_dir "$dir")" -f Makefile -f <(printf 'print-%%:\n\t@printf "%%s\\t%%s\\t%%s\\n" "$*" "$(origin $*)" "$($*)"\n') \
        "${margs[@]}" $(printf 'print-%s ' "$@") 2> /dev/null
}

# check_dir <каталог> — при успехе печатает версию компилятора/интерпретатора,
# иначе — чего не хватает, и возвращает 1
check_dir() {
    local dir="$1" missing=() origin value var tool="" version

    [[ -d "$(lang_dir "$dir")" ]] || { echo "нет каталога src/${src_of[$dir]:-$dir}"; return 1; }

    if [[ -n "${compilers[$dir]}" ]]; then
        # Компиляторы, явно заданные в Makefile каталога или в make_flags; версию сверяем
        # у первого из них (для Java это JAVA — среда, в которой запускаются тесты)
        while IFS=$'\t' read -r var origin value; do
            [[ "$origin" == file || "$origin" == "command line" ]] || continue
            tool="${tool:-$value}"
            have "$value" || missing+=("$var=$value")
        done < <(make_vars "$dir" JAVA CC FC JAVAC RUSTC GO LDC NIM OCAML SWIFTC ZIG CRYSTAL DART MOJO VC LISP)
        # Если в Makefile компилятор вписан прямо в команду (как go в src/go), берем его из compilers
        if [[ -z "$tool" ]]; then
            tool="${compilers[$dir]}"
            have "$tool" || missing+=("$tool")
        fi
        # gccgo собирает через "go build -compiler=gccgo", поэтому нужен и go
        [[ "$dir" == gccgo ]] && ! have go && missing+=("go")
        # Java: если JDK нужной версии не нашелся ни по одному пути, так и пишем
        if [[ "$dir" == java-* && "$tool" == нет-JDK-* ]]; then
            missing=("JDK ${dir#java-} (искали: ${jdk_candidates[$dir]})")
        fi
    else
        tool="${interpreters[$dir]}"
        have "${interpreters[$dir]}" || missing+=("${interpreters[$dir]%% *}")
        [[ -n "${script_ext[$dir]}" ]] || missing+=("расширение в script_ext")
    fi

    (( ${#missing[@]} == 0 )) || { echo "не найдено: ${missing[*]}"; return 1; }

    version=$(tool_version "$tool")
    if [[ -n "${versions[$dir]}" ]]; then
        grep -qE "${versions[$dir]}" <<< "$version" || { echo "другая версия: ${tool%% *} — $version"; return 1; }
    fi
    # При успехе печатаем версию, чтобы в сводке было видно, что именно будет мериться
    echo "$version"
}

echo "Проверка окружения (платформа $arch$( (( ${#local_dirs[@]} )) && echo ", набор из local.conf")$( (( single_core )) && echo ", одно ядро: $pin_cpu")$( [[ -n "$PLB_ISOLATED" ]] && echo ", изолировано")):"
ready_dirs=()
# Пропущенные языки по причинам — для предложения установить недостающее
missing_dirs=()          # не найден компилятор/интерпретатор
declare -A other_version # другая версия: язык -> найденная версия
declare -A skip_reason   # почему язык пропущен — для сводки в конце --dry-run
declare -A found_version # версия, которую напечатал компилятор/интерпретатор, — в результаты
for dir in "${dirs[@]}"; do
    if problem=$(check_dir "$dir"); then
        printf '  %-20s OK  %s\n' "$dir" "$problem"
        ready_dirs+=("$dir")
        found_version[$dir]="$problem"
    else
        printf '  %-20s ПРОПУЩЕН: %s\n' "$dir" "$problem"
        skip_reason[$dir]="$problem"
        case "$problem" in
            "не найдено:"*) missing_dirs+=("$dir") ;;
            "другая версия:"*) other_version[$dir]="${problem#*— }" ;;
        esac
    fi
done

# offer_install [проблема с модулями...] — в конце --check и --dry-run: что поставить,
# чтобы пропущенные языки заработали. Ставит только с согласия пользователя
offer_install() {
    (( ${PLB_NO_OFFER:-0} )) && return
    local dir pkg pkgs=() avail=() absent=() no_pkg=() answer pm_cmd

    for dir in "${missing_dirs[@]}"; do
        if [[ -n "${packages[$dir]}" ]]; then
            pkgs+=(${packages[$dir]})
        else
            no_pkg+=("$dir")
        fi
    done
    for pkg in "${tool_packages[@]}"; do
        command -v "$pkg" > /dev/null || pkgs+=("$pkg")
    done
    (( ${#pkgs[@]} + ${#no_pkg[@]} + ${#other_version[@]} + $# )) || return 0

    echo
    echo "Чего не хватает:"
    if (( ${#pkgs[@]} )); then
        if [[ -n "$pkg_manager" ]]; then
            if ! query_repos "${pkgs[@]}"; then
                echo "  Нужные пакеты (проверить по репозиториям не удалось): ${pkgs[*]}"
                echo "Чтобы установить: sudo $( [[ "$pkg_manager" == apt ]] && echo apt-get || echo dnf ) install ${pkgs[*]}"
                return 0
            fi
            for pkg in "${pkgs[@]}"; do
                if [[ -n "${repo_ver[$pkg]}" ]]; then
                    avail+=("$pkg")
                elif centos10 && [[ " ${epel_packages[*]} " == *" $pkg "* ]]; then
                    avail+=("$pkg")   # появится после подключения EPEL
                else
                    absent+=("$pkg")
                fi
            done
        else
            absent=("${pkgs[@]}")
        fi
        (( ${#avail[@]} )) && echo "  Пакеты, которые можно установить: ${avail[*]}"
        if (( ${#absent[@]} )); then
            [[ -n "$pkg_manager" ]] && echo "  Пакетов нет в репозиториях ($pkg_manager): ${absent[*]}" \
                || echo "  Нужны пакеты (dnf и apt не найдены, ставить вручную): ${absent[*]}"
        fi
    fi
    (( ${#no_pkg[@]} )) && echo "  Не ставится из репозиториев (см. причины выше): ${no_pkg[*]}"
    if (( ${#other_version[@]} )); then
        echo "  Установлена другая версия, а нужна та, что в имени языка (поставьте ее вручную):"
        for dir in $(printf '%s\n' "${!other_version[@]}" | sort); do
            echo "    $dir: ${other_version[$dir]}"
        done
    fi
    (( $# )) && { echo "  Не хватает модулей:"; printf '    %s\n' "$@"; }

    (( ${#avail[@]} )) || return 0
    pm_cmd="sudo $( [[ "$pkg_manager" == apt ]] && echo apt-get || echo dnf ) install ${avail[*]}"
    if [[ -t 0 && -t 1 ]]; then
        read -r -p "Установить недостающие пакеты? [y/N] " answer
        [[ "$answer" == [yYдД]* ]] || return 0
        if centos10; then enable_epel || return 0; fi
        apt_update && install_packages "${avail[@]}" || return 0
        echo "Повторная проверка:"
        # По абсолютному пути: к этому моменту скрипт мог перейти в каталог языка
        PLB_NO_OFFER=1 exec "$script_path" "${orig_args[@]}"
    else
        echo "Чтобы установить: $pm_cmd"
    fi
}
echo "Готово к запуску: ${#ready_dirs[@]} из ${#dirs[@]}"

if (( check_only )); then
    (( install )) || offer_install
    # --check: код 0, только если готовы все языки
    (( ${#ready_dirs[@]} == ${#dirs[@]} )) && exit 0 || exit 1
fi
if (( ! ${#ready_dirs[@]} )); then
    echo "Ошибка: нет ни одного языка, готового к запуску"
    (( dry_run )) && offer_install
    exit 1
fi

#Сохранение результатов
(( dry_run )) || mkdir -p "$script_dir/results"
# Платформа в имени файла — чтобы результаты разных машин не путались при сравнении
case "$arch" in
    x86_64) platform=x86 ;;
    loongarch64) platform=la64 ;;
    *) platform=$arch ;;
esac
results_file="$script_dir/results/results-$(date +%Y%m%d-%H%M%S)$( (( single_core )) && echo -single-core)$( (( isolate )) && echo -isolated)-$platform.json"
# Промежуточные результаты: по строке JSON на тест
results_lines="${results_file%.json}.jsonl"

# ---------------------------------------------------
# Функции

# run_test <имя теста> <команда...>
# Запускает команду iteration раз в текущем каталоге и дописывает результат в results_file
run_test() {
    local test_name="$1"; shift
    local times_ns=() start end

    echo "($dir) $test_name: $*"
    for (( i = 1; i <= iteration; i++ )); do
        start=$(date +%s%N)
        # stdin — тоже /dev/null: иначе при запуске из терминала ROOT включает проверку
        # указателей интерактивной сессии (TRint: isatty(0) -> --ptrcheck) и мерится не в
        # пакетном режиме, как остальные языки
        "$@" < /dev/null &> /dev/null
        local status=$?
        end=$(date +%s%N)

        if (( status != 0 )); then
            echo "Ошибка: ($dir) $test_name завершился с кодом $status, результат не записан"
            return 1
        fi
        times_ns+=($(( end - start )))
        echo "  $i/$iteration: $(( (end - start) / 1000000 )) мс"
    done

    # Среднее и выборочная дисперсия (n-1), времена в секундах с точностью до мкс
    jq -nc --arg language "$dir" --arg version "${found_version[$dir]}" --arg test_name "$test_name" '
        def r6: . * 1e6 | round / 1e6;
        [$ARGS.positional[] | tonumber / 1e9 | r6] as $t
        | ($t | add / length) as $avg
        | (if ($t | length) > 1 then ($t | map((. - $avg) * (. - $avg)) | add / (length - 1)) else 0 end) as $var
        | {language: $language, version: $version, test_name: $test_name, elapsed_times: $t,
           average: ($avg | r6), variance: ($var | r6), standard_deviation: ($var | sqrt | r6)}
    ' --args "${times_ns[@]}" >> "$results_lines"

    # Пересобираем итоговый JSON после каждого теста, чтобы прерванный прогон не терялся
    jq -s 'group_by(.language) | map({language: .[0].language, version: .[0].version, tests: map(del(.language, .version))})' \
        "$results_lines" > "$results_file"
}

# test_command <тест>
# В текущем каталоге языка заполняет cmd командой запуска теста; cmd пустой, если теста нет.
# В dry-run собранных файлов еще нет, поэтому для собираемых языков спрашиваем make,
# есть ли у него цель и исходники для теста
test_command() {
    local test="$1" target="$1" script
    cmd=()
    if [[ -n "${compilers[$dir]}" ]]; then
        [[ "$dir" == java-* ]] && target="$test.class"
        if (( dry_run )); then
            make_args "$dir"
            make -n "${margs[@]}" "$target" &> /dev/null || return
        elif [[ "$dir" == java-* ]]; then
            [[ -f "$target" ]] || return
        else
            [[ -x "$target" ]] || return
        fi
        if [[ "$dir" == java-* ]]; then
            cmd=("$(make_vars "$dir" JAVA | cut -f3)" "$test")
        else
            cmd=("./$test")
        fi
    else
        script="$test.${script_ext[$dir]}"
        # В src/elixir и src/scheme тест nqueen называется nqueens
        [[ -f "$script" ]] || script="${test}s.${script_ext[$dir]}"
        [[ -f "$script" ]] || return
        cmd=(${interpreters[$dir]} "$script")
    fi

    if (( single_core )); then
        # Среды выполнения с фоновыми потоками (сборка мусора, JIT): явно говорим, что ядро одно.
        # ActiveProcessorCount есть с Java 8u191; на более старых JVM флаг пропускается
        case "$dir" in
            java-*) cmd=("${cmd[0]}" -XX:+IgnoreUnrecognizedVMOptions -XX:ActiveProcessorCount=1 "${cmd[@]:1}") ;;
            go|go-*|gccgo) cmd=(env GOMAXPROCS=1 "${cmd[@]}") ;;
            nodejs|nodejs-*) cmd=("${cmd[0]}" --single-threaded "${cmd[@]:1}") ;;
        esac
        # Все потоки процесса — на одном ядре
        cmd=(taskset -c "$pin_cpu" "${cmd[@]}")
    fi
}

# check_script <файл>
# Для dry-run: проверяет, что интерпретатор языка разбирает файл теста и находит нужные ему
# модули/библиотеки (например, bit для Lua). Печатает, что не так; код возврата 1 при проблеме
check_script() {
    local file="$1" interp=(${interpreters[$dir]}) out m missing=()
    case "${file##*.}" in
        py)
            # Синтаксис и модули из import/from ... import через ast
            out=$("${interp[@]}" - "$file" 2>&1 <<'EOF'
import ast, sys, importlib.util
tree = ast.parse(open(sys.argv[1]).read())
mods = {a.name.split(".")[0] for n in ast.walk(tree) if isinstance(n, ast.Import) for a in n.names}
mods |= {n.module.split(".")[0] for n in ast.walk(tree) if isinstance(n, ast.ImportFrom) and n.module and n.level == 0}
bad = [m for m in sorted(mods) if importlib.util.find_spec(m) is None]
print(" ".join(bad))
sys.exit(1 if bad else 0)
EOF
) || { [[ "$out" == *Error* ]] && echo "синтаксическая ошибка" || echo "нет модулей: $out"; return 1; }
            ;;
        pl)
            # perl -c компилирует файл и загружает модули из use
            out=$("${interp[@]}" -c "$file" 2>&1) && return 0
            m=$(grep -oE "Can't locate [^ ]+" <<< "$out" | sed "s/Can't locate //; s/\.pm$//; s|/|::|g" | sort -u | tr '\n' ' ')
            [[ -n "$m" ]] && echo "нет модулей: $m" || echo "ошибка компиляции: $(head -1 <<< "$out")"
            return 1
            ;;
        rb)
            "${interp[@]}" -c "$file" &> /dev/null || { echo "синтаксическая ошибка"; return 1; }
            for m in $(sed -nE "s/^\s*require\s+['\"]([^'\"]+)['\"].*/\1/p" "$file"); do
                "${interp[@]}" -e "require '$m'" &> /dev/null || missing+=("$m")
            done
            ;;
        php)
            "${interp[@]}" -l "$file" &> /dev/null || { echo "синтаксическая ошибка"; return 1; }
            ;;
        js)
            # У gjs нет режима проверки синтаксиса, проверяем только node
            if [[ "$dir" == nodejs || "$dir" == nodejs-* ]]; then
                "${interp[@]}" --check "$file" &> /dev/null || { echo "синтаксическая ошибка (возможно, версия node слишком старая)"; return 1; }
            fi
            ;;
        lua)
            "${interp[@]}" -e "assert(loadfile('$file'))" &> /dev/null || { echo "синтаксическая ошибка"; return 1; }
            # Модули из require и библиотека bit, которая встроена только в LuaJIT
            for m in $( { sed -nE "s/.*require[ (]*['\"]([^'\"]+)['\"].*/\1/p" "$file"; grep -qE '\bbit\.' "$file" && echo bit; } | sort -u); do
                "${interp[@]}" -e "require('$m')" &> /dev/null || missing+=("$m")
            done
            ;;
    esac
    (( ${#missing[@]} == 0 )) || { echo "нет модулей: ${missing[*]}"; return 1; }
}

# ---------------------------------------------------
# Меин

if (( dry_run )); then
    echo "Холостой прогон: ничего не собирается и не запускается"
    found=0 total=0 module_problems=()
    declare -A no_test test_error   # язык -> тесты без реализации; язык -> "тест: ошибка" через ;
    for dir in "${ready_dirs[@]}"; do
        cd "$(lang_dir "$dir")" || continue
        echo "$dir:"
        for test in "${tests[@]}"; do
            (( total++ ))
            test_command "$test"
            if (( ${#cmd[@]} )) && [[ -n "${interpreters[$dir]}" ]] && ! problem=$(check_script "${cmd[-1]}"); then
                printf '  %-8s ОШИБКА: %s (%s)\n' "$test" "$problem" "${cmd[*]}"
                module_problems+=("$dir $test: $problem")
                test_error[$dir]+="${test_error[$dir]:+; }$test: $problem"
            elif (( ${#cmd[@]} )); then
                (( found++ ))
                printf '  %-8s %s\n' "$test" "${cmd[*]}"
            else
                printf '  %-8s нет теста\n' "$test"
                no_test[$dir]+="${no_test[$dir]:+, }$test"
            fi
        done
    done
    echo "Будет запущено тестов: $found из $total (по $iteration раз)"

    # Сводка: что не будет запущено и почему
    if (( ${#no_test[@]} + ${#test_error[@]} + ${#skip_reason[@]} )); then
        echo
        echo "Не будет запущено:"
        for dir in "${dirs[@]}"; do
            if [[ -n "${skip_reason[$dir]}" ]]; then
                printf '  %-20s весь язык (%s) — %s\n' "$dir" "${tests[*]}" "${skip_reason[$dir]}"
                continue
            fi
            [[ -n "${no_test[$dir]}" ]] \
                && printf '  %-20s %s — нет реализации в src/%s\n' "$dir" "${no_test[$dir]}" "${src_of[$dir]:-$dir}"
            [[ -n "${test_error[$dir]}" ]] && printf '  %-20s %s\n' "$dir" "${test_error[$dir]}"
        done
    fi
    offer_install "${module_problems[@]}"
    # Холостой прогон выполнен — успех, даже если часть тестов не запустится (это видно в сводке)
    exit 0
fi

work_root="$script_dir/work"

# Удаляет рабочий каталог языка, если не задан --keep-work
drop_work() {
    (( keep_work )) && return
    cd "$script_dir" && rm -rf "$work"
}

for dir in "${ready_dirs[@]}"; do
    # Собираем и запускаем в рабочей копии каталога языка: в src не остается собранных
    # файлов, а языки с общим шаблоном (c-gcc и c-clang из src/c) не мешают друг другу
    work="$work_root/$dir"
    rm -rf "$work" && mkdir -p "$work" && cp -r "$(lang_dir "$dir")/." "$work/" && cd "$work" \
        || { echo "Ошибка: не удалось подготовить рабочий каталог $work"; continue; }
    echo "Язык: $dir (тесты из src/${src_of[$dir]:-$dir}, рабочий каталог $work)"

    if [[ -n "${compilers[$dir]}" ]]; then
        make_args "$dir"
        make clean "${margs[@]}"
        # -k: если не собрался один тест, остальные все равно собираются и запускаются
        make -k "${margs[@]}" || echo "Предупреждение: make в $dir завершился с ошибкой, часть тестов может быть пропущена"
    fi

    for test in "${tests[@]}"; do
        test_command "$test"
        if (( ${#cmd[@]} )); then
            run_test "$test" "${cmd[@]}"
        else
            echo "$dir: $test не найден"
        fi
    done
    drop_work
done
(( keep_work )) && echo "Рабочие каталоги языков оставлены в $work_root" || rmdir "$work_root" 2> /dev/null

rm -f "$results_lines"
if [[ -f "$results_file" ]]; then
    echo "Результаты записаны в $results_file"
    exit 0
else
    echo "Ни один тест не выполнился, результатов нет"
    exit 1
fi
# ---------------------------------------------------

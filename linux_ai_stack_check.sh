#!/usr/bin/env bash

set -u

LABEL_WIDTH=30
SEPARATOR_WIDTH=118
UNKNOWN="Unknown"

FOOTER_COMPANY="HansolTS"
FOOTER_DEPARTMENT="Technical Support Team"
FOOTER_BUILD="ver.26731-1.00"
FOOTER_PRODUCT="Linux AI Stack Validation Utility"

display_width() {
    LC_ALL=C.UTF-8 printf '%s\n' "$1" |
        LC_ALL=C.UTF-8 wc -L
}

repeat_char() {
    local character="$1"
    local count="$2"

    printf '%*s' "$count" '' | tr ' ' "$character"
}

print_item() {
    local label="$1"
    local value="${2:-}"
    local width
    local padding

    [ -n "$value" ] || value="$UNKNOWN"

    width=$(display_width "$label")
    padding=$((LABEL_WIDTH - width))
    (( padding < 1 )) && padding=1

    printf '%s%*s : %s\n' "$label" "$padding" "" "$value"
}

print_section() {
    echo
    repeat_char '=' "$SEPARATOR_WIDTH"
    echo
    printf ' %s\n' "$1"
    repeat_char '=' "$SEPARATOR_WIDTH"
    echo
}

print_footer_row() {
    local left="$1"
    local right="${2:-}"
    local content_width=$((SEPARATOR_WIDTH - 4))
    local left_width
    local right_width
    local padding

    left_width=$(display_width "$left")
    right_width=$(display_width "$right")
    padding=$((content_width - left_width - right_width))
    (( padding < 1 )) && padding=1

    printf '| %s%*s%s |\n' \
        "$left" \
        "$padding" \
        "" \
        "$right"
}

print_footer() {
    local owner="${FOOTER_COMPANY} / ${FOOTER_DEPARTMENT}"
    local build="Build: ${FOOTER_BUILD}"

    echo
    printf '+'
    repeat_char '-' $((SEPARATOR_WIDTH - 2))
    printf '+\n'

    print_footer_row "$owner"
    print_footer_row "$FOOTER_PRODUCT" "$build"

    printf '+'
    repeat_char '-' $((SEPARATOR_WIDTH - 2))
    printf '+\n'
}

#
# Docker / NVIDIA Container Toolkit / Conda / Python AI 패키지 확인
#

TARGET_USER=${SUDO_USER:-${USER:-}}

if [ -z "$TARGET_USER" ]; then
    TARGET_USER=$(id -un 2>/dev/null || printf '%s' "root")
fi

TARGET_HOME=$(
    getent passwd "$TARGET_USER" 2>/dev/null |
        awk -F: 'NR == 1 { print $6 }'
)

[ -n "$TARGET_HOME" ] || TARGET_HOME=${HOME:-/root}

CONDA_COMMAND=""
CONDA_BASE=""
CONDA_ENV_NAMES=()
CONDA_ENV_PATHS=()
PYTHON_TARGET_NAMES=()
PYTHON_TARGET_PATHS=()

# 맨 아래 검증 요약에 사용할 상태 값입니다.
CONDA_VALIDATION_RESULT="FAIL"
PYTORCH_GPU_VALIDATION_RESULT="FAIL"
TENSORFLOW_VALIDATION_RESULT="FAIL"

get_dpkg_package_rows() {
    dpkg-query -W \
        -f='${binary:Package}\t${Version}\t${db:Status-Abbrev}\n' \
        "$@" \
        2>/dev/null |
        while IFS=$'\t' read -r package version status; do
            if [[ "$status" == ii* ]]; then
                printf '%s\t%s\n' "$package" "$version"
            fi
        done |
        sort -uV
}

get_rpm_package_rows() {
    local package_pattern="$1"

    rpm -qa --qf '%{NAME}\t%{VERSION}-%{RELEASE}\n' 2>/dev/null |
        grep -E "$package_pattern" |
        sort -uV || true
}

print_package_table() {
    local rows="$1"
    local title="${2:-Install Package}"
    local package=""
    local version=""

    [ -n "$rows" ] || return

    echo
    printf '%-46s  %s\n' "$title" "VERSION"
    repeat_char '-' "$SEPARATOR_WIDTH"
    echo

    while IFS=$'\t' read -r package version; do
        [ -n "$package" ] || continue
        printf '%-46s  %s\n' "$package" "$version"
    done <<< "$rows"
}

check_docker() {
    local installed=0
    local docker_command=""
    local docker_version=""
    local client_version=""
    local server_version=""
    local packages=""

    docker_command=$(command -v docker 2>/dev/null || true)

    if [ -n "$docker_command" ]; then
        installed=1
        docker_version=$(
            "$docker_command" --version 2>/dev/null || true
        )
        client_version=$(
            "$docker_command" version \
                --format '{{.Client.Version}}' \
                2>/dev/null || true
        )
        server_version=$(
            "$docker_command" version \
                --format '{{.Server.Version}}' \
                2>/dev/null || true
        )
    fi

    if command -v dpkg-query >/dev/null 2>&1; then
        packages=$(
            get_dpkg_package_rows \
                docker-ce \
                docker-ce-cli \
                docker.io \
                moby-engine \
                moby-cli
        )
    elif command -v rpm >/dev/null 2>&1; then
        packages=$(get_rpm_package_rows '^(docker|docker-ce|docker-ce-cli|moby-engine|moby-cli)[[:space:]]')
    fi

    [ -n "$packages" ] && installed=1

    if [ "$installed" -eq 0 ]; then
        print_item "Installed" "no"
        return
    fi

    print_item "Installed" "yes"
    print_item "Docker Version" "${client_version:-${docker_version:-확인 불가}}"
    if [ -n "$server_version" ]; then
        print_item "Docker Engine Version" "$server_version"
    else
        print_item "Docker Engine Version" "데몬 연결 불가 또는 미실행"
    fi

}

check_nvidia_container_toolkit() {
    local installed=0
    local toolkit_version=""
    local cli_version=""
    local runtime_version=""
    local packages=""

    if command -v nvidia-ctk >/dev/null 2>&1; then
        installed=1
        toolkit_version=$(
            nvidia-ctk --version 2>/dev/null |
                awk 'NR == 1 { print $NF; exit }' || true
        )
    fi

    if command -v nvidia-container-cli >/dev/null 2>&1; then
        installed=1
        cli_version=$(
            nvidia-container-cli --version 2>/dev/null |
                awk -F':[[:space:]]*' '
                    tolower($1) == "cli-version" ||
                    tolower($1) == "version" {
                        print $2
                        exit
                    }
                ' || true
        )
    fi

    if command -v nvidia-container-runtime >/dev/null 2>&1; then
        installed=1
        runtime_version=$(
            nvidia-container-runtime --version 2>/dev/null |
                awk 'NR == 1 { print $NF; exit }' || true
        )
    fi

    if command -v dpkg-query >/dev/null 2>&1; then
        packages=$(
            get_dpkg_package_rows \
                'nvidia-container-toolkit*' \
                'nvidia-container-runtime*' \
                'libnvidia-container*'
        )
    elif command -v rpm >/dev/null 2>&1; then
        packages=$(get_rpm_package_rows '^(nvidia-container-toolkit|nvidia-container-runtime|libnvidia-container)')
    fi

    [ -n "$packages" ] && installed=1

    if [ "$installed" -eq 0 ]; then
        print_item "Installed" "no"
        return
    fi

    print_item "Installed" "yes"
    print_item "Toolkit Version" "${toolkit_version:-확인 불가}"
    print_item "Container CLI Version" "${cli_version:-확인 불가}"
    print_item "Runtime Version" "${runtime_version:-확인 불가}"
}

find_conda_command() {
    local candidate=""
    local -a candidates=()

    candidate=$(command -v conda 2>/dev/null || true)
    [ -n "$candidate" ] && candidates+=("$candidate")

    candidates+=(
        "$TARGET_HOME/anaconda3/bin/conda"
        "$TARGET_HOME/miniconda3/bin/conda"
        "$TARGET_HOME/miniforge3/bin/conda"
        "$TARGET_HOME/mambaforge/bin/conda"
        "/opt/conda/bin/conda"
        "/opt/anaconda3/bin/conda"
        "/opt/miniconda3/bin/conda"
        "/usr/local/anaconda3/bin/conda"
        "/usr/local/miniconda3/bin/conda"
    )

    for candidate in "${candidates[@]}"; do
        if [ -x "$candidate" ]; then
            CONDA_COMMAND=$candidate
            return 0
        fi
    done

    # 사용자 홈에 사용자 지정 이름으로 설치된 Conda도 제한된 깊이에서 찾습니다.
    while IFS= read -r candidate; do
        if [ -x "$candidate" ]; then
            CONDA_COMMAND=$candidate
            return 0
        fi
    done < <(
        find "$TARGET_HOME" \
            -maxdepth 3 \
            -type f \
            -path '*/bin/conda' \
            -perm -u+x \
            2>/dev/null |
            sort |
            head -n 10
    )

    return 1
}

get_conda_distribution() {
    local base_name=""

    base_name=${CONDA_BASE##*/}

    case "${base_name,,}" in
        anaconda*)  printf '%s' "Anaconda" ;;
        miniconda*) printf '%s' "Miniconda" ;;
        miniforge*) printf '%s' "Miniforge" ;;
        mambaforge*) printf '%s' "Mambaforge" ;;
        *)
            if compgen -G "$CONDA_BASE/conda-meta/anaconda-*.json" >/dev/null 2>&1; then
                printf '%s' "Anaconda"
            else
                printf '%s' "Conda"
            fi
            ;;
    esac
}

get_python_version() {
    local python_command="$1"

    if [ -x "$python_command" ]; then
        PYTHONNOUSERSITE=1 "$python_command" -c \
            'import sys; print(".".join(map(str, sys.version_info[:3])))' \
            2>/dev/null || true
    fi
}

register_python_target() {
    local name="$1"
    local python_command="$2"
    local existing=""
    local resolved=""
    local index=0

    [ -x "$python_command" ] || return

    resolved=$(readlink -f "$python_command" 2>/dev/null || printf '%s' "$python_command")

    for index in "${!PYTHON_TARGET_PATHS[@]}"; do
        existing=$(readlink -f "${PYTHON_TARGET_PATHS[$index]}" 2>/dev/null || printf '%s' "${PYTHON_TARGET_PATHS[$index]}")
        [ "$existing" = "$resolved" ] && return
    done

    PYTHON_TARGET_NAMES+=("$name")
    PYTHON_TARGET_PATHS+=("$python_command")
}

collect_conda_environments() {
    local env_output=""
    local line=""
    local env_name=""
    local env_path=""
    local display_name=""
    local active=""
    local found_base=0
    local index=0

    CONDA_ENV_NAMES=()
    CONDA_ENV_PATHS=()

    env_output=$(
        HOME="$TARGET_HOME" "$CONDA_COMMAND" env list 2>/dev/null || true
    )

    while IFS= read -r line; do
        [ -n "$line" ] || continue
        [[ "$line" =~ ^[[:space:]]*# ]] && continue

        env_path=$(printf '%s\n' "$line" | awk '{ print $NF }')
        [[ "$env_path" = /* ]] || continue

        env_name=$(printf '%s\n' "$line" | awk '{ print $1 }')
        active=""

        if [[ "$line" =~ (^|[[:space:]])\*([[:space:]]|$) ]]; then
            active=" *"
        fi

        if [ "$env_path" = "$CONDA_BASE" ]; then
            env_name="base"
            found_base=1
        elif [ "$env_name" = "$env_path" ] || [ "$env_name" = "*" ]; then
            env_name=${env_path##*/}
        fi

        display_name="${env_name}${active}"
        CONDA_ENV_NAMES+=("$display_name")
        CONDA_ENV_PATHS+=("$env_path")
    done <<< "$env_output"

    if [ "$found_base" -eq 0 ] && [ -n "$CONDA_BASE" ]; then
        CONDA_ENV_NAMES=("base" "${CONDA_ENV_NAMES[@]}")
        CONDA_ENV_PATHS=("$CONDA_BASE" "${CONDA_ENV_PATHS[@]}")
    fi

    for index in "${!CONDA_ENV_PATHS[@]}"; do
        register_python_target \
            "${CONDA_ENV_NAMES[$index]% *}" \
            "${CONDA_ENV_PATHS[$index]}/bin/python"
    done
}

register_system_python_targets() {
    local python3_command=""
    local python_command=""
    local python3_dir=""
    local python_dir=""

    python3_command=$(command -v python3 2>/dev/null || true)
    if [ -n "$python3_command" ]; then
        register_python_target "System (python3)" "$python3_command"
        python3_dir=${python3_command%/*}
    fi

    python_command=$(command -v python 2>/dev/null || true)
    if [ -n "$python_command" ]; then
        python_dir=${python_command%/*}

        # 같은 가상환경의 python/python3가 중복 표시되지 않도록 합니다.
        if [ -z "$python3_command" ] || [ "$python_dir" != "$python3_dir" ]; then
            register_python_target "System (python)" "$python_command"
        fi
    fi
}

check_conda() {
    local conda_version=""
    local distribution=""
    local base_python_version=""
    local env_python_version=""
    local index=0

    if ! find_conda_command; then
        print_item "Installed" "no"
        register_system_python_targets
        return
    fi

    CONDA_BASE=$(
        HOME="$TARGET_HOME" "$CONDA_COMMAND" info --base 2>/dev/null || true
    )

    if [ -z "$CONDA_BASE" ]; then
        CONDA_BASE=${CONDA_COMMAND%/bin/conda}
    fi

    conda_version=$(
        HOME="$TARGET_HOME" "$CONDA_COMMAND" --version 2>/dev/null |
            sed -E 's/^[^0-9]*//' || true
    )
    distribution=$(get_conda_distribution)
    base_python_version=$(get_python_version "$CONDA_BASE/bin/python")

    CONDA_VALIDATION_RESULT="PASS"

    print_item "Installed" "yes"
    print_item "Distribution" "$distribution"
    print_item "Conda Version" "${conda_version:-확인 불가}"
    print_item "Install Path" "$CONDA_BASE"
    print_item "Python Version" "${base_python_version:-미설치}"

    collect_conda_environments

    if [ "${#CONDA_ENV_PATHS[@]}" -gt 0 ]; then
        echo
        printf '%-34s  %-16s  %s\n' \
            "Conda Environment" "PYTHON VERSION" "PATH"
        repeat_char '-' "$SEPARATOR_WIDTH"
        echo

        for index in "${!CONDA_ENV_PATHS[@]}"; do
            env_python_version=$(
                get_python_version "${CONDA_ENV_PATHS[$index]}/bin/python"
            )
            [ -n "$env_python_version" ] || env_python_version="not installed"

            printf '%-34s  %-16s  %s\n' \
                "${CONDA_ENV_NAMES[$index]}" \
                "$env_python_version" \
                "${CONDA_ENV_PATHS[$index]}"
        done
    fi

    register_system_python_targets
}

probe_python_distribution() {
    local python_command="$1"
    shift

    PYTHONNOUSERSITE=1 "$python_command" - "$@" 2>/dev/null <<'PY'
import importlib.metadata as metadata
import sys

for distribution in sys.argv[1:]:
    try:
        version = metadata.version(distribution)
    except metadata.PackageNotFoundError:
        continue
    except Exception:
        continue
    print(f"{distribution}\t{version}")
    raise SystemExit(0)

raise SystemExit(1)
PY
}

PYTORCH_VALIDATION_ENV_NAMES=()
PYTORCH_VALIDATION_RESULTS=()
TENSORFLOW_VALIDATION_ENV_NAMES=()
TENSORFLOW_VALIDATION_RESULTS=()

print_environment_header() {
    local framework="$1"
    local environment_name="$2"

    echo
    repeat_char '-' "$SEPARATOR_WIDTH"
    echo
    printf ' %s Environment: %s\n' "$framework" "$environment_name"
    repeat_char '-' "$SEPARATOR_WIDTH"
    echo
}

print_probe_rows() {
    local rows="$1"
    local key=""
    local value=""

    while IFS=$'\t' read -r key value; do
        [ -n "$key" ] || continue
        print_item "$key" "$value"
    done <<< "$rows"
}

probe_pytorch_runtime() {
    local python_command="$1"

    PYTHONNOUSERSITE=1 "$python_command" - 2>/dev/null <<'PY'
def clean(value):
    text = str(value).replace("\t", " ").replace("\r", " ").replace("\n", " ")
    return " ".join(text.split())


def emit(key, value):
    print(f"{key}\t{clean(value)}")


try:
    import torch
except BaseException as exc:
    emit("PyTorch Import", "FAIL")
    emit("Import Error", f"{type(exc).__name__}: {exc}")
    emit("PyTorch GPU Validation", "FAIL")
    raise SystemExit(0)

emit("PyTorch Import", "PASS")
emit("PyTorch CUDA Build", getattr(torch.version, "cuda", None) or "n/a")

try:
    cudnn_available = bool(torch.backends.cudnn.is_available())
except BaseException:
    cudnn_available = False

try:
    cudnn_version = torch.backends.cudnn.version() or "n/a"
except BaseException:
    cudnn_version = "n/a"

emit("cuDNN Available", cudnn_available)

try:
    cuda_available = bool(torch.cuda.is_available())
    device_count = int(torch.cuda.device_count()) if cuda_available else 0
except BaseException:
    cuda_available = False
    device_count = 0

emit("CUDA Available", cuda_available)
emit("CUDA Device Count", device_count)

for index in range(device_count):
    try:
        properties = torch.cuda.get_device_properties(index)
        name = properties.name
        memory = f"{properties.total_memory / (1024 ** 3):.2f} GiB"
    except BaseException as exc:
        name = f"확인 실패 ({type(exc).__name__})"
        memory = "n/a"

    emit(f"GPU {index} Name", name)
    emit(f"GPU {index} Memory", memory)

matrix_result = "SKIP (CUDA unavailable)"
conv_result = "SKIP (CUDA unavailable)"

if cuda_available and device_count > 0:
    try:
        with torch.inference_mode():
            left = torch.randn((512, 512), device="cuda", dtype=torch.float32)
            right = torch.randn((512, 512), device="cuda", dtype=torch.float32)
            result = left @ right
            if not bool(torch.isfinite(result).all().item()):
                raise RuntimeError("non-finite matrix result")
            torch.cuda.synchronize()
        matrix_result = "PASS"
    except BaseException as exc:
        matrix_result = f"FAIL ({type(exc).__name__}: {exc})"

    if not cudnn_available:
        conv_result = "SKIP (cuDNN unavailable)"
    else:
        try:
            with torch.inference_mode():
                source = torch.randn((2, 3, 64, 64), device="cuda", dtype=torch.float32)
                weight = torch.randn((16, 3, 3, 3), device="cuda", dtype=torch.float32)
                result = torch.nn.functional.conv2d(source, weight, padding=1)
                if not bool(torch.isfinite(result).all().item()):
                    raise RuntimeError("non-finite convolution result")
                torch.cuda.synchronize()
            conv_result = "PASS"
        except BaseException as exc:
            conv_result = f"FAIL ({type(exc).__name__}: {exc})"

emit("CUDA Matrix Test", matrix_result)
emit("cuDNN Conv2D Test", conv_result)

validation = (
    cuda_available
    and device_count > 0
    and matrix_result == "PASS"
    and conv_result == "PASS"
)
emit("PyTorch GPU Validation", "PASS" if validation else "FAIL")
PY
}

probe_tensorflow_runtime() {
    local python_command="$1"

    PYTHONNOUSERSITE=1 TF_CPP_MIN_LOG_LEVEL=3 \
        "$python_command" - 2>/dev/null <<'PY'
def clean(value):
    text = str(value).replace("\t", " ").replace("\r", " ").replace("\n", " ")
    return " ".join(text.split())


def emit(key, value):
    print(f"{key}\t{clean(value)}")


try:
    import tensorflow as tf
except BaseException as exc:
    emit("TensorFlow Import", "FAIL")
    emit("Import Error", f"{type(exc).__name__}: {exc}")
    emit("TensorFlow GPU Validation", "FAIL")
    raise SystemExit(0)

emit("TensorFlow Import", "PASS")

try:
    build_info = tf.sysconfig.get_build_info() or {}
except BaseException:
    build_info = {}

try:
    built_with_cuda = bool(tf.test.is_built_with_cuda())
except BaseException:
    built_with_cuda = False

emit("Built With CUDA", built_with_cuda)
emit("TensorFlow CUDA Build", build_info.get("cuda_version", "n/a"))
emit("TensorFlow cuDNN Build", build_info.get("cudnn_version", "n/a"))

try:
    gpu_devices = tf.config.list_physical_devices("GPU")
except BaseException:
    gpu_devices = []

emit("GPU Available", bool(gpu_devices))
emit("GPU Device Count", len(gpu_devices))

for index, device in enumerate(gpu_devices):
    name = getattr(device, "name", f"GPU:{index}")
    try:
        details = tf.config.experimental.get_device_details(device) or {}
        name = details.get("device_name", name)
    except BaseException:
        pass

    emit(f"GPU {index} Name", name)

matrix_result = "SKIP (GPU unavailable)"
conv_result = "SKIP (GPU unavailable)"

if gpu_devices:
    try:
        with tf.device("/GPU:0"):
            left = tf.random.normal((512, 512), dtype=tf.float32)
            right = tf.random.normal((512, 512), dtype=tf.float32)
            result = tf.linalg.matmul(left, right)
            finite = bool(tf.reduce_all(tf.math.is_finite(result)).numpy())
            if not finite:
                raise RuntimeError("non-finite matrix result")
        matrix_result = "PASS"
    except BaseException as exc:
        matrix_result = f"FAIL ({type(exc).__name__}: {exc})"

    try:
        with tf.device("/GPU:0"):
            source = tf.random.normal((2, 64, 64, 3), dtype=tf.float32)
            filters = tf.random.normal((3, 3, 3, 16), dtype=tf.float32)
            result = tf.nn.conv2d(source, filters, strides=1, padding="SAME")
            finite = bool(tf.reduce_all(tf.math.is_finite(result)).numpy())
            if not finite:
                raise RuntimeError("non-finite convolution result")
        conv_result = "PASS"
    except BaseException as exc:
        conv_result = f"FAIL ({type(exc).__name__}: {exc})"

emit("GPU Matrix Test", matrix_result)
emit("cuDNN Conv2D Test", conv_result)

validation = (
    built_with_cuda
    and bool(gpu_devices)
    and matrix_result == "PASS"
    and conv_result == "PASS"
)
emit("TensorFlow GPU Validation", "PASS" if validation else "FAIL")
PY
}

check_pytorch_validation() {
    local index=0
    local target_index=0
    local python_command=""
    local environment_name=""
    local package_info=""
    local package_name=""
    local package_version=""
    local probe_output=""
    local validation_result="FAIL"
    local -a target_indices=()

    PYTORCH_GPU_VALIDATION_RESULT="FAIL"
    PYTORCH_VALIDATION_ENV_NAMES=()
    PYTORCH_VALIDATION_RESULTS=()

    for index in "${!PYTHON_TARGET_PATHS[@]}"; do
        python_command=${PYTHON_TARGET_PATHS[$index]}
        package_info=$(probe_python_distribution "$python_command" "torch" || true)
        [ -n "$package_info" ] && target_indices+=("$index")
    done

    if [ "${#target_indices[@]}" -eq 0 ]; then
        print_item "Installed" "no"
        return
    fi

    print_item "Installed" "yes"

    for target_index in "${target_indices[@]}"; do
        python_command=${PYTHON_TARGET_PATHS[$target_index]}
        environment_name=${PYTHON_TARGET_NAMES[$target_index]}
        package_info=$(probe_python_distribution "$python_command" "torch" || true)
        IFS=$'\t' read -r package_name package_version <<< "$package_info"

        print_environment_header "PyTorch" "$environment_name"
        print_item "Install Package" "${package_name:-torch}"
        print_item "Package Version" "${package_version:-확인 불가}"

        probe_output=$(probe_pytorch_runtime "$python_command" || true)
        if [ -z "$probe_output" ]; then
            probe_output=$'PyTorch Import\tFAIL\nImport Error\t실행 결과를 가져오지 못했습니다.\nPyTorch GPU Validation\tFAIL'
        fi

        echo
        print_probe_rows "$probe_output"

        validation_result=$(
            printf '%s\n' "$probe_output" |
                awk -F'\t' '$1 == "PyTorch GPU Validation" { print $2; exit }'
        )
        [ -n "$validation_result" ] || validation_result="FAIL"

        PYTORCH_VALIDATION_ENV_NAMES+=("$environment_name")
        PYTORCH_VALIDATION_RESULTS+=("$validation_result")

        if [ "$validation_result" = "PASS" ]; then
            PYTORCH_GPU_VALIDATION_RESULT="PASS"
        fi
    done
}

check_tensorflow_validation() {
    local index=0
    local target_index=0
    local python_command=""
    local environment_name=""
    local package_info=""
    local package_name=""
    local package_version=""
    local probe_output=""
    local validation_result="FAIL"
    local -a target_indices=()

    TENSORFLOW_VALIDATION_RESULT="FAIL"
    TENSORFLOW_VALIDATION_ENV_NAMES=()
    TENSORFLOW_VALIDATION_RESULTS=()

    for index in "${!PYTHON_TARGET_PATHS[@]}"; do
        python_command=${PYTHON_TARGET_PATHS[$index]}
        package_info=$(
            probe_python_distribution \
                "$python_command" \
                "tensorflow" \
                "tensorflow-cpu" \
                "tensorflow-gpu" \
                "tensorflow-intel" \
                "tf-nightly" \
                "tf-nightly-cpu" || true
        )
        [ -n "$package_info" ] && target_indices+=("$index")
    done

    if [ "${#target_indices[@]}" -eq 0 ]; then
        print_item "Installed" "no"
        return
    fi

    print_item "Installed" "yes"

    for target_index in "${target_indices[@]}"; do
        python_command=${PYTHON_TARGET_PATHS[$target_index]}
        environment_name=${PYTHON_TARGET_NAMES[$target_index]}
        package_info=$(
            probe_python_distribution \
                "$python_command" \
                "tensorflow" \
                "tensorflow-cpu" \
                "tensorflow-gpu" \
                "tensorflow-intel" \
                "tf-nightly" \
                "tf-nightly-cpu" || true
        )
        IFS=$'\t' read -r package_name package_version <<< "$package_info"

        print_environment_header "TensorFlow" "$environment_name"
        print_item "Install Package" "${package_name:-tensorflow}"
        print_item "Package Version" "${package_version:-확인 불가}"

        probe_output=$(probe_tensorflow_runtime "$python_command" || true)
        if [ -z "$probe_output" ]; then
            probe_output=$'TensorFlow Import\tFAIL\nImport Error\t실행 결과를 가져오지 못했습니다.\nTensorFlow GPU Validation\tFAIL'
        fi

        echo
        print_probe_rows "$probe_output"

        validation_result=$(
            printf '%s\n' "$probe_output" |
                awk -F'\t' '$1 == "TensorFlow GPU Validation" { print $2; exit }'
        )
        [ -n "$validation_result" ] || validation_result="FAIL"

        TENSORFLOW_VALIDATION_ENV_NAMES+=("$environment_name")
        TENSORFLOW_VALIDATION_RESULTS+=("$validation_result")

        if [ "$validation_result" = "PASS" ]; then
            TENSORFLOW_VALIDATION_RESULT="PASS"
        fi
    done
}

print_ai_validation_summary() {
    local overall_result="PASS"
    local index=0
    local label=""

    if [ "$CONDA_VALIDATION_RESULT" != "PASS" ] ||
       [ "$PYTORCH_GPU_VALIDATION_RESULT" != "PASS" ] ||
       [ "$TENSORFLOW_VALIDATION_RESULT" != "PASS" ]; then
        overall_result="CHECK REQUIRED"
    fi

    print_section "PyTorch / TensorFlow 검증 요약"
    print_item "Anaconda / Conda" "$CONDA_VALIDATION_RESULT"

    echo
    if [ "${#PYTORCH_VALIDATION_ENV_NAMES[@]}" -eq 0 ]; then
        print_item "PyTorch Environment" "NOT FOUND"
    else
        for index in "${!PYTORCH_VALIDATION_ENV_NAMES[@]}"; do
            label="PyTorch Env (${PYTORCH_VALIDATION_ENV_NAMES[$index]})"
            print_item "$label" "${PYTORCH_VALIDATION_RESULTS[$index]}"
        done
    fi
    print_item "PyTorch GPU Validation" "$PYTORCH_GPU_VALIDATION_RESULT"

    echo
    if [ "${#TENSORFLOW_VALIDATION_ENV_NAMES[@]}" -eq 0 ]; then
        print_item "TensorFlow Environment" "NOT FOUND"
    else
        for index in "${!TENSORFLOW_VALIDATION_ENV_NAMES[@]}"; do
            label="TensorFlow Env (${TENSORFLOW_VALIDATION_ENV_NAMES[$index]})"
            print_item "$label" "${TENSORFLOW_VALIDATION_RESULTS[$index]}"
        done
    fi
    print_item "TensorFlow GPU Validation" "$TENSORFLOW_VALIDATION_RESULT"

    echo
    print_item "Overall Result" "$overall_result"
}
#
# Docker 설치 상태
#

print_section "Docker 설치 상태"

check_docker

#
# NVIDIA Container Toolkit 설치 상태
#

print_section "NVIDIA Container Toolkit 설치 상태"

check_nvidia_container_toolkit

#
# Anaconda / Miniconda 및 Python 환경 상태
#

print_section "Anaconda / Miniconda 설치 상태"

check_conda

#
# PyTorch 설치 정보 및 GPU 동작 검증
#

print_section "PyTorch 설치 정보 및 동작 검증"

check_pytorch_validation

#
# TensorFlow 설치 정보 및 GPU 동작 검증
#

print_section "TensorFlow 설치 정보 및 동작 검증"

check_tensorflow_validation

#
# AI 프레임워크 최종 검증 요약
#

print_ai_validation_summary

print_footer

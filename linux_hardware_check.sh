#!/usr/bin/env bash

set -u

LABEL_WIDTH=30
SEPARATOR_WIDTH=118
UNKNOWN="Unknown"

FOOTER_COMPANY="HansolTS"
FOOTER_DEPARTMENT="Technical Support Team"
FOOTER_BUILD="ver.261023-2.13"
FOOTER_PRODUCT="Linux Hardware & CUDA Validation Utility"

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

# 여러 줄 값을 첫 줄의 값 시작 위치에 맞춰 정렬하여 출력합니다.
# 첫 줄에는 라벨과 ':'를 표시하고, 이후 줄은 값 위치에만 이어서 표시합니다.
print_multiline_item() {
    local label="$1"
    local value="${2:-}"
    local line=""
    local first_line=1

    [ -n "$value" ] || value="$UNKNOWN"

    while IFS= read -r line || [ -n "$line" ]; do
        if [ "$first_line" -eq 1 ]; then
            print_item "$label" "$line"
            first_line=0
        else
            printf '%*s   %s\n' "$LABEL_WIDTH" "" "$line"
        fi
    done <<< "$value"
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

read_dmi() {
    local file="$1"

    if [ -r "$file" ]; then
        tr -d '\0\n' < "$file"
    fi
}

# SMBIOS/DMI에 자주 들어가는 기본 문자열은 실제 모델 정보로 사용하지 않습니다.
is_meaningful_dmi_value() {
    local value="${1:-}"
    local normalized=""

    normalized=$(
        printf '%s' "$value" |
            tr '[:upper:]' '[:lower:]' |
            sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//; s/[[:space:]]+/ /g'
    )

    case "$normalized" in
        ""|\
        "unknown"|\
        "not specified"|\
        "not applicable"|\
        "none"|\
        "n/a"|\
        "na"|\
        "default string"|\
        "system product name"|\
        "system manufacturer"|\
        "to be filled by o.e.m."|\
        "to be filled by oem"|\
        "o.e.m."|\
        "oem")
            return 1
            ;;
    esac

    return 0
}

# 제조사 표기를 보고서용으로 짧고 일관되게 정리합니다.
normalize_system_vendor() {
    local vendor="${1:-}"
    local lower=""

    lower=$(printf '%s' "$vendor" | tr '[:upper:]' '[:lower:]')

    case "$lower" in
        *asustek*|"asus"*)
            printf '%s' "ASUS"
            ;;
        *"dell inc"*|"dell"*)
            printf '%s' "Dell"
            ;;
        *"hewlett packard enterprise"*|"hpe"*)
            printf '%s' "HPE"
            ;;
        *"hewlett-packard"*|"hp"*)
            printf '%s' "HP"
            ;;
        *"super micro"*|*"supermicro"*)
            printf '%s' "Supermicro"
            ;;
        *"gigabyte"*)
            printf '%s' "GIGABYTE"
            ;;
        *"lenovo"*)
            printf '%s' "Lenovo"
            ;;
        *"fujitsu"*)
            printf '%s' "Fujitsu"
            ;;
        *"cisco"*)
            printf '%s' "Cisco"
            ;;
        *"inspur"*)
            printf '%s' "Inspur"
            ;;
        *"tyan"*)
            printf '%s' "TYAN"
            ;;
        *"intel"*)
            printf '%s' "Intel"
            ;;
        *)
            printf '%s' "$vendor"
            ;;
    esac
}

# 시스템/베어본 모델명을 확인합니다.
# 1) 권한 없이 읽을 수 있는 sysfs DMI
# 2) dmidecode (실행 권한이 있는 경우)
# 3) ipmitool FRU (설치되어 있고 접근 가능한 경우)
# 순서로 확인하며, 의미 없는 OEM 기본 문자열은 "확인 불가" 처리합니다.
detect_server_barebone_model() {
    local vendor=""
    local product=""
    local friendly_vendor=""
    local fru_info=""
    local combined=""

    vendor=$(read_dmi /sys/class/dmi/id/sys_vendor)
    product=$(read_dmi /sys/class/dmi/id/product_name)

    if ! is_meaningful_dmi_value "$vendor"; then
        vendor=""
    fi

    if ! is_meaningful_dmi_value "$product"; then
        product=""
    fi

    # sysfs에서 모델명을 얻지 못했을 때 SMBIOS Type 1을 다시 확인합니다.
    if [ -z "$product" ] && command -v dmidecode >/dev/null 2>&1; then
        product=$(dmidecode -s system-product-name 2>/dev/null || true)
        product=$(printf '%s' "$product" | head -n 1 | xargs)

        if ! is_meaningful_dmi_value "$product"; then
            product=""
        fi

        if [ -z "$vendor" ]; then
            vendor=$(dmidecode -s system-manufacturer 2>/dev/null || true)
            vendor=$(printf '%s' "$vendor" | head -n 1 | xargs)

            if ! is_meaningful_dmi_value "$vendor"; then
                vendor=""
            fi
        fi
    fi

    # DMI에도 모델명이 없으면 BMC/IPMI FRU를 짧게 확인합니다.
    if [ -z "$product" ] && command -v ipmitool >/dev/null 2>&1; then
        if command -v timeout >/dev/null 2>&1; then
            fru_info=$(timeout 3 ipmitool fru 2>/dev/null || true)
        else
            fru_info=$(ipmitool fru 2>/dev/null || true)
        fi

        product=$(
            printf '%s\n' "$fru_info" |
                awk -F: '
                    /^[[:space:]]*Product Name[[:space:]]*:/ {
                        value=$2
                        sub(/^[[:space:]]+/, "", value)
                        sub(/[[:space:]]+$/, "", value)
                        print value
                        exit
                    }
                '
        )

        if ! is_meaningful_dmi_value "$product"; then
            product=""
        fi

        if [ -z "$vendor" ]; then
            vendor=$(
                printf '%s\n' "$fru_info" |
                    awk -F: '
                        /^[[:space:]]*Product Manufacturer[[:space:]]*:/ {
                            value=$2
                            sub(/^[[:space:]]+/, "", value)
                            sub(/[[:space:]]+$/, "", value)
                            print value
                            exit
                        }
                    '
            )

            if ! is_meaningful_dmi_value "$vendor"; then
                vendor=""
            fi
        fi
    fi

    [ -n "$product" ] || return

    if [ -n "$vendor" ]; then
        friendly_vendor=$(normalize_system_vendor "$vendor")
    fi

    # Product Name 자체에 제조사명이 이미 포함되어 있으면 중복해서 붙이지 않습니다.
    if [ -n "$friendly_vendor" ]; then
        if printf '%s' "$product" | grep -qiF "$friendly_vendor"; then
            combined="$product"
        else
            combined="$friendly_vendor $product"
        fi
    else
        combined="$product"
    fi

    printf '%s' "$combined" | xargs
}

package_is_installed() {
    local package="$1"
    local status=""

    command -v dpkg-query >/dev/null 2>&1 || return 1

    status=$(
        dpkg-query -W \
            -f='${db:Status-Abbrev}' \
            "$package" 2>/dev/null || true
    )

    [[ "$status" == ii* ]]
}

detect_os_type() {
    local os_id=""
    local gui_detected=0
    local default_target=""
    local pkg
    local cmd

    if [ -r /etc/os-release ]; then
        os_id=$(
            awk -F= '
                /^ID=/ {
                    value=$2
                    gsub(/"/, "", value)
                    print tolower(value)
                    exit
                }
            ' /etc/os-release
        )
    fi

    # 기본 부팅 대상이 graphical.target인지 확인
    if command -v systemctl >/dev/null 2>&1; then
        default_target=$(
            systemctl get-default 2>/dev/null || true
        )

        if [ "$default_target" = "graphical.target" ]; then
            gui_detected=1
        fi
    fi

    # Ubuntu 계열 디스플레이 매니저 설정 확인
    if [ -s /etc/X11/default-display-manager ]; then
        gui_detected=1
    fi

    # 실제 데스크톱/디스플레이 매니저 실행 파일 확인
    for cmd in \
        gdm \
        gdm3 \
        sddm \
        lightdm \
        gnome-shell \
        startplasma-x11 \
        startplasma-wayland \
        xfce4-session \
        mate-session \
        cinnamon-session
    do
        if command -v "$cmd" >/dev/null 2>&1; then
            gui_detected=1
            break
        fi
    done

    case "$os_id" in
        ubuntu)
            # Ubuntu는 단순히 gdm/gnome-shell 실행 파일이 존재한다는 이유만으로
            # Desktop으로 판정하지 않습니다. 서버에서도 드라이버/관리 패키지 의존성으로
            # GUI 구성요소가 일부 설치될 수 있기 때문입니다.
            #
            # 판정 우선순위:
            # 1) Ubuntu Desktop 계열 메타 패키지가 설치되어 있으면 Desktop
            # 2) ubuntu-server 메타 패키지가 설치되어 있으면 Server
            # 3) 설치 미디어 정보가 Ubuntu Server이면 Server
            # 4) 위 정보가 없을 때만 graphical.target + display-manager 설정을 함께 확인
            local ubuntu_desktop_meta=0
            local ubuntu_server_meta=0
            local ubuntu_media_info=""

            for pkg in \
                ubuntu-desktop \
                ubuntu-desktop-minimal \
                kubuntu-desktop \
                xubuntu-desktop \
                lubuntu-desktop \
                ubuntu-mate-desktop \
                ubuntu-budgie-desktop \
                ubuntustudio-desktop
            do
                if package_is_installed "$pkg"; then
                    ubuntu_desktop_meta=1
                    break
                fi
            done

            if package_is_installed ubuntu-server; then
                ubuntu_server_meta=1
            fi

            if [ "$ubuntu_desktop_meta" -eq 1 ]; then
                printf '%s' "Ubuntu Desktop"
            elif [ "$ubuntu_server_meta" -eq 1 ]; then
                printf '%s' "Ubuntu Server"
            else
                if [ -r /var/log/installer/media-info ]; then
                    ubuntu_media_info=$(cat /var/log/installer/media-info 2>/dev/null || true)
                fi

                if printf '%s\n' "$ubuntu_media_info" | grep -Eqi 'Ubuntu[- ]Server|Server'; then
                    printf '%s' "Ubuntu Server"
                elif [ "$default_target" = "graphical.target" ] && \
                     [ -s /etc/X11/default-display-manager ]; then
                    printf '%s' "Ubuntu Desktop"
                else
                    printf '%s' "Ubuntu Server"
                fi
            fi
            ;;

        rocky)
            # Rocky에서 대표적인 GUI 패키지 설치 여부 확인
            if command -v rpm >/dev/null 2>&1; then
                for pkg in \
                    gdm \
                    gnome-shell \
                    plasma-desktop \
                    sddm \
                    lightdm \
                    xfce4-session \
                    mate-session-manager \
                    cinnamon
                do
                    if rpm -q "$pkg" >/dev/null 2>&1; then
                        gui_detected=1
                        break
                    fi
                done
            fi

            if [ "$gui_detected" -eq 1 ]; then
                printf '%s' "Rocky GUI"
            else
                printf '%s' "Rocky Minimal"
            fi
            ;;

        *)
            if [ -n "$os_id" ]; then
                printf '기타 Linux (%s)' "$os_id"
            else
                printf '%s' "확인 불가"
            fi
            ;;
    esac
}

find_nvcc_binary() {
    local candidate=""

    # 1. 현재 실행 환경의 PATH
    candidate=$(command -v nvcc 2>/dev/null || true)
    if [ -n "$candidate" ] && [ -x "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    # 2. CUDA 기본 심볼릭 링크
    candidate="/usr/local/cuda/bin/nvcc"
    if [ -x "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    # 3. 버전별 CUDA 설치 경로
    for candidate in /usr/local/cuda-*/bin/nvcc; do
        if [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    # 4. 배포판 또는 관리자가 사용하는 대체 경로
    candidate="/opt/cuda/bin/nvcc"
    if [ -x "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    return 1
}

run_nvcc_version() {
    local nvcc_binary="$1"

    # nvcc 자체가 비정상 상태이더라도 전체 점검이 멈추지 않도록 제한 시간을 둡니다.
    # timeout이 없는 매우 오래된 환경에서는 무제한 실행하지 않고 버전 조회를 생략합니다.
    command -v timeout >/dev/null 2>&1 || return 1
    timeout -k 1s 10s "$nvcc_binary" -V </dev/null
}

find_sudo_user_nvcc() {
    local sudo_user="${SUDO_USER:-}"
    local user_record=""
    local user_home=""
    local user_shell=""
    local user_nvcc=""
    local -a shell_options=(-lc)

    # sudo로 실행된 경우에만 원래 사용자의 로그인 PATH를 확인합니다.
    # 사용자 초기화 파일이 멈춰도 전체 점검이 중단되지 않도록 timeout이
    # 제공되는 환경에서만 이 fallback을 사용합니다.
    [ "${EUID:-$(id -u)}" -eq 0 ] || return 1
    [ -n "$sudo_user" ] && [ "$sudo_user" != "root" ] || return 1
    [[ "$sudo_user" =~ ^[A-Za-z0-9._-]+$ ]] || return 1
    command -v getent >/dev/null 2>&1 || return 1
    command -v timeout >/dev/null 2>&1 || return 1

    user_record=$(
        timeout -k 1s 5s getent passwd "$sudo_user" 2>/dev/null |
            head -n 1
    )
    [ -n "$user_record" ] || return 1

    user_home=$(printf '%s\n' "$user_record" | awk -F: '{ print $6 }')
    user_shell=$(printf '%s\n' "$user_record" | awk -F: '{ print $7 }')
    [ -n "$user_home" ] || return 1
    [ -x "$user_shell" ] || return 1

    case "${user_shell##*/}" in
        bash|zsh|ksh|mksh)
            shell_options=(-lic)
            ;;
    esac

    # 사용자 초기화 파일은 반드시 해당 사용자 권한으로만 읽고 실행합니다.
    # 여기서 찾은 사용자 소유 경로를 root 권한으로 실행하지 않습니다.
    # Bash 계열 셸은 .bashrc 등에 추가된 CUDA PATH도 확인하되,
    # 제한 시간과 닫힌 표준 입력으로 초기화 파일의 무한 대기를 방지합니다.
    if command -v runuser >/dev/null 2>&1 && command -v env >/dev/null 2>&1; then
        user_nvcc=$(
            timeout -k 1s 5s \
                runuser -u "$sudo_user" -- \
                env \
                    HOME="$user_home" \
                    USER="$sudo_user" \
                    LOGNAME="$sudo_user" \
                    SHELL="$user_shell" \
                    "$user_shell" "${shell_options[@]}" 'command -v nvcc 2>/dev/null' \
                </dev/null \
                2>/dev/null |
                awk '/^\/.*\/nvcc$/ { path=$0 } END { print path }'
        )
    elif command -v sudo >/dev/null 2>&1; then
        user_nvcc=$(
            timeout -k 1s 5s \
                sudo -n -H -u "$sudo_user" -- \
                    "$user_shell" "${shell_options[@]}" 'command -v nvcc 2>/dev/null' \
                </dev/null \
                2>/dev/null |
                awk '/^\/.*\/nvcc$/ { path=$0 } END { print path }'
        )
    else
        return 1
    fi

    case "$user_nvcc" in
        /*/nvcc)
            [ -x "$user_nvcc" ] || return 1
            printf '%s\n' "$user_nvcc"
            ;;
        *)
            return 1
            ;;
    esac
}

run_sudo_user_nvcc_version() {
    local user_nvcc="$1"
    local sudo_user="${SUDO_USER:-}"

    # 사용자 PATH에서 찾은 실행 파일은 권한 상승 없이 원래 사용자로 실행합니다.
    # 버전 조회도 제한 시간과 닫힌 표준 입력을 적용합니다.
    command -v timeout >/dev/null 2>&1 || return 1

    if command -v runuser >/dev/null 2>&1; then
        timeout -k 1s 10s \
            runuser -u "$sudo_user" -- "$user_nvcc" -V </dev/null
    elif command -v sudo >/dev/null 2>&1; then
        timeout -k 1s 10s \
            sudo -n -H -u "$sudo_user" -- "$user_nvcc" -V </dev/null
    else
        return 1
    fi
}

extract_cudnn_semver() {
    local value="$1"

    if [[ "$value" =~ ([0-9]+)\.([0-9]+)\.([0-9]+) ]]; then
        printf '%s.%s.%s\n' \
            "${BASH_REMATCH[1]}" \
            "${BASH_REMATCH[2]}" \
            "${BASH_REMATCH[3]}"
        return 0
    fi

    return 1
}

extract_cudnn_package_semver() {
    local value="${1#*:}"
    local pattern='^v?([0-9]+)\.([0-9]+)\.([0-9]+)($|[^0-9])'

    if [[ "$value" =~ $pattern ]]; then
        printf '%s.%s.%s\n' \
            "${BASH_REMATCH[1]}" \
            "${BASH_REMATCH[2]}" \
            "${BASH_REMATCH[3]}"
        return 0
    fi

    return 1
}

read_cudnn_header_number() {
    local header_file="$1"
    local macro_name="$2"

    awk -v macro_name="$macro_name" '
        $1 == "#define" && $2 == macro_name {
            value=$3
            gsub(/[^0-9]/, "", value)
            if (value ~ /^[0-9]+$/) {
                print value
                exit
            }
        }
    ' "$header_file" 2>/dev/null
}

check_cudnn() {
    local found=0
    local packages=""
    local debian_packages=""
    local rpm_packages=""
    local ldconfig_output=""
    local libraries=""
    local runtime_line=""
    local runtime_name=""
    local runtime_path=""
    local resolved_runtime=""
    local runtime_location=""
    local runtime_root=""
    local runtime_major=""
    local runtime_package=""
    local package_owner=""
    local active_nvcc=""
    local resolved_nvcc=""
    local active_cuda_root=""
    local exact_version=""
    local fallback_major=""
    local header=""
    local header_major=""
    local package_major=""
    local cudnn_version="확인 불가"
    local file=""
    local root=""
    local root_key=""
    local pkg=""
    local package_base=""
    local version=""
    local status=""
    local candidate_major=""
    local candidate_minor=""
    local candidate_patch=""
    local candidate_version=""
    local package_versions=""
    local library_line=""
    local library_name=""
    local library_path=""
    local -a root_candidates=()
    local -a cudnn_roots=()
    local -a header_candidates=()
    local -A root_seen=()
    local -A header_seen=()

    #
    # 실제 cuDNN payload 패키지만 수집합니다.
    # local-repo/keyring/frontend/samples/docs는 설치 판정에서 제외합니다.
    #
    if command -v dpkg-query >/dev/null 2>&1; then
        debian_packages=$(
            dpkg-query -W \
                -f='${binary:Package}\t${Version}\t${db:Status-Abbrev}\n' \
                'libcudnn*' \
                'cudnn*' \
                2>/dev/null |
            while IFS=$'\t' read -r pkg version status; do
                [[ "$status" == ii* ]] || continue
                package_base=${pkg%%:*}

                case "$package_base" in
                    *local-repo*|*keyring*|*repository*|*frontend*|*samples*|*doc*)
                        continue
                        ;;
                    libcudnn[0-9]*|cudnn[0-9]*|libcudnn|libcudnn-dev|cudnn)
                        printf '%s\t%s\n' "$pkg" "$version"
                        ;;
                esac
            done
        )
    fi

    if command -v rpm >/dev/null 2>&1; then
        rpm_packages=$(
            rpm -qa --qf '%{NAME}\t%{VERSION}-%{RELEASE}\n' 2>/dev/null |
            while IFS=$'\t' read -r pkg version; do
                case "$pkg" in
                    *local-repo*|*keyring*|*repository*|*frontend*|*samples*|*doc*)
                        continue
                        ;;
                    libcudnn[0-9]*|cudnn[0-9]*|libcudnn|libcudnn-devel|cudnn)
                        printf '%s\t%s\n' "$pkg" "$version"
                        ;;
                esac
            done
        )
    fi

    packages=$(
        printf '%s\n%s\n' "$debian_packages" "$rpm_packages" |
            awk 'NF' |
            sort -uV
    )
    [ -z "$packages" ] || found=1

    #
    # ldconfig가 우선하는 base libcudnn.so 런타임을 기준으로 삼습니다.
    # base가 없으면 구성요소 라이브러리의 경로/major만 보조 근거로 사용합니다.
    #
    if command -v ldconfig >/dev/null 2>&1; then
        ldconfig_output=$(ldconfig -p 2>/dev/null || true)
        libraries=$(
            printf '%s\n' "$ldconfig_output" |
                grep -E 'libcudnn[^[:space:]]*\.so' |
                sort -u || true
        )

        runtime_line=$(
            printf '%s\n' "$ldconfig_output" |
                awk '$1 ~ /^libcudnn\.so(\.[0-9]+)*$/ {
                    print
                    exit
                }'
        )

        if [ -z "$runtime_line" ]; then
            runtime_line=$(
                printf '%s\n' "$ldconfig_output" |
                    awk '$1 ~ /^libcudnn[^[:space:]]*\.so(\.[0-9]+)*$/ {
                        print
                        exit
                    }'
            )
        fi

        [ -z "$libraries" ] || found=1
    fi

    if [ -n "$runtime_line" ]; then
        runtime_name=$(printf '%s\n' "$runtime_line" | awk '{ print $1 }')
        runtime_path=$(
            printf '%s\n' "$runtime_line" |
                awk -F'=>[[:space:]]*' 'NF > 1 { print $2 }'
        )

        if [[ "$runtime_name" =~ \.so\.([0-9]+) ]]; then
            runtime_major="${BASH_REMATCH[1]}"
        fi

        if [ -n "$runtime_path" ] &&
           command -v readlink >/dev/null 2>&1; then
            resolved_runtime=$(
                readlink -f -- "$runtime_path" 2>/dev/null || true
            )
        fi

        runtime_location="${resolved_runtime:-$runtime_path}"
        case "$runtime_location" in
            */targets/*)
                runtime_root=${runtime_location%%/targets/*}
                ;;
            */lib64/*)
                runtime_root=${runtime_location%/lib64/*}
                ;;
            */lib/*)
                runtime_root=${runtime_location%/lib/*}
                ;;
        esac

        # 정확 버전은 base libcudnn.so가 실제로 연결한 파일명에서만 읽습니다.
        case "$runtime_name" in
            libcudnn.so|libcudnn.so.*)
                if [ -n "$resolved_runtime" ] && [ -e "$resolved_runtime" ]; then
                    candidate_version=$(
                        extract_cudnn_semver "${resolved_runtime##*/}" || true
                    )
                    [ -z "$candidate_version" ] ||
                        exact_version="$candidate_version"
                elif [ -n "$runtime_path" ] && [ -e "$runtime_path" ]; then
                    candidate_version=$(
                        extract_cudnn_semver "${runtime_path##*/}" || true
                    )
                    [ -z "$candidate_version" ] ||
                        exact_version="$candidate_version"
                fi
                ;;
        esac
    fi

    #
    # 헤더 검색 순서: 선택된 런타임 트리 -> 현재 CUDA -> 시스템 -> 버전별 CUDA.
    # 런타임이 있으면 같은 트리와 같은 major의 헤더만 정확 버전 근거로 씁니다.
    #
    [ -z "$runtime_root" ] || root_candidates+=("$runtime_root")

    active_nvcc="${NVCC_BIN:-${SUDO_USER_NVCC:-}}"
    if [ -n "$active_nvcc" ]; then
        if command -v readlink >/dev/null 2>&1; then
            resolved_nvcc=$(readlink -f -- "$active_nvcc" 2>/dev/null || true)
        fi
        [ -n "$resolved_nvcc" ] || resolved_nvcc="$active_nvcc"
        case "$resolved_nvcc" in
            */bin/nvcc)
                active_cuda_root=${resolved_nvcc%/bin/nvcc}
                root_candidates+=("$active_cuda_root")
                ;;
        esac
    fi

    root_candidates+=("/usr/local/cuda" "/usr")
    for root in \
        /usr/local/cuda-* \
        /usr/local/cudnn \
        /opt/cuda \
        /opt/cuda-* \
        /opt/cudnn \
        /opt/nvidia/cudnn
    do
        [ -d "$root" ] && root_candidates+=("$root")
    done

    for root in "${root_candidates[@]}"; do
        [ -n "$root" ] && [ -d "$root" ] || continue
        root_key="$root"

        if command -v readlink >/dev/null 2>&1; then
            root_key=$(readlink -f -- "$root" 2>/dev/null || printf '%s' "$root")
        fi
        [ -n "$root_key" ] || root_key="$root"
        [ -z "${root_seen[$root_key]:-}" ] || continue

        root_seen["$root_key"]=1
        cudnn_roots+=("$root")
    done

    for root in "${cudnn_roots[@]}"; do
        for file in \
            "$root"/include/cudnn_version.h \
            "$root"/include/cudnn_version_v*.h \
            "$root"/include/cudnn.h \
            "$root"/include/*-linux-gnu/cudnn_version.h \
            "$root"/include/*-linux-gnu/cudnn_version_v*.h \
            "$root"/include/*-linux-gnu/cudnn.h \
            "$root"/targets/*/include/cudnn_version.h \
            "$root"/targets/*/include/cudnn_version_v*.h \
            "$root"/targets/*/include/cudnn.h
        do
            [ -r "$file" ] || continue
            [ -z "${header_seen[$file]:-}" ] || continue
            header_seen["$file"]=1
            header_candidates+=("$file")
            found=1
        done
    done

    for file in "${header_candidates[@]}"; do
        candidate_major=$(read_cudnn_header_number "$file" "CUDNN_MAJOR")
        candidate_minor=$(read_cudnn_header_number "$file" "CUDNN_MINOR")
        candidate_patch=$(read_cudnn_header_number "$file" "CUDNN_PATCHLEVEL")

        if [ -n "$runtime_line" ]; then
            [ -n "$runtime_root" ] || continue
            [[ "$file" == "$runtime_root"/* ]] || continue
            if [ -n "$runtime_major" ]; then
                [ "$candidate_major" = "$runtime_major" ] || continue
            fi
        fi

        [ -n "$header" ] || header="$file"
        if [ -z "$header_major" ] &&
           [[ "$candidate_major" =~ ^[0-9]+$ ]]; then
            header_major="$candidate_major"
        fi

        if [ -z "$exact_version" ] &&
           [[ "$candidate_major" =~ ^[0-9]+$ ]] &&
           [[ "$candidate_minor" =~ ^[0-9]+$ ]] &&
           [[ "$candidate_patch" =~ ^[0-9]+$ ]]; then
            exact_version="${candidate_major}.${candidate_minor}.${candidate_patch}"
            header="$file"
        fi
    done

    #
    # 헤더/실제 파일명에서 정확 버전이 없으면, 선택된 런타임 파일을
    # 소유한 패키지 버전을 사용합니다. 수동 설치는 package fallback을 하지 않습니다.
    #
    if [ -n "$runtime_line" ] && [ -n "$runtime_location" ]; then
        if command -v dpkg-query >/dev/null 2>&1; then
            for file in "$runtime_path" "$resolved_runtime"; do
                [ -n "$file" ] || continue
                package_owner=$(
                    dpkg-query -S "$file" 2>/dev/null |
                        awk -F': ' 'NR == 1 { print $1; exit }'
                )
                if [ -n "$package_owner" ]; then
                    runtime_package="$package_owner"
                    break
                fi
            done
        fi

        if [ -z "$runtime_package" ] &&
           command -v rpm >/dev/null 2>&1; then
            runtime_package=$(
                rpm -qf --qf '%{NAME}\n' "$runtime_location" 2>/dev/null |
                    awk 'NR == 1 { print; exit }'
            )
        fi
    fi

    while IFS=$'\t' read -r pkg version; do
        [ -n "$pkg" ] || continue
        candidate_version=$(extract_cudnn_package_semver "$version" || true)

        package_base=${pkg%%:*}
        if [[ "$package_base" =~ ^(lib)?cudnn([0-9]+) ]]; then
            candidate_major="${BASH_REMATCH[2]}"
            if [ -z "$package_major" ] ||
               [ "$candidate_major" -gt "$package_major" ]; then
                package_major="$candidate_major"
            fi
        fi

        if [ -z "$exact_version" ] && [ -n "$runtime_package" ] &&
           [ "${pkg%%:*}" = "${runtime_package%%:*}" ] &&
           [ -n "$candidate_version" ]; then
            if [ -z "$runtime_major" ] ||
               [ "${candidate_version%%.*}" = "$runtime_major" ]; then
                exact_version="$candidate_version"
            fi
        fi

        if [ -z "$runtime_line" ] && [ -n "$candidate_version" ]; then
            [ -z "$package_versions" ] || package_versions+=$'\n'
            package_versions+="$candidate_version"
        fi
    done <<< "$packages"

    if [ -z "$exact_version" ] && [ -z "$runtime_line" ] &&
       [ -n "$package_versions" ]; then
        exact_version=$(
            printf '%s\n' "$package_versions" |
                LC_ALL=C sort -Vr -u |
                awk 'NR == 1 { print; exit }'
        )
    fi

    if [ -n "$runtime_major" ]; then
        fallback_major="$runtime_major"
    elif [ -n "$header_major" ]; then
        fallback_major="$header_major"
    elif [ -n "$package_major" ]; then
        fallback_major="$package_major"
    fi

    if [ -n "$exact_version" ]; then
        cudnn_version="$exact_version"
    elif [ -n "$fallback_major" ]; then
        cudnn_version="${fallback_major}.x (정확한 하위 버전 확인 불가)"
    fi

    if [ "$found" -eq 1 ]; then
        print_item "Installed" "yes"
    else
        print_item "Installed" "no"
        return
    fi

    print_item "cuDNN Version" "$cudnn_version"
    print_item "Header" "${header:-확인 불가}"

    if [ -n "$packages" ]; then
        echo
        printf '%-46s  %s\n' "Install Package" "VERSION"
        repeat_char '-' "$SEPARATOR_WIDTH"
        echo

        while IFS=$'\t' read -r pkg version; do
            [ -n "$pkg" ] || continue
            printf '%-46s  %s\n' "$pkg" "$version"
        done <<< "$packages"
    fi

    if [ -n "$libraries" ]; then
        echo
        printf '%-46s  %s\n' "Shared Libraries" "PATH"
        repeat_char '-' "$SEPARATOR_WIDTH"
        echo

        while IFS= read -r library_line; do
            [ -n "$library_line" ] || continue
            library_name=$(printf '%s\n' "$library_line" | awk '{ print $1 }')
            library_path=$(
                printf '%s\n' "$library_line" |
                    awk -F'=>[[:space:]]*' 'NF > 1 { print $2 }'
            )

            [ -n "$library_path" ] || library_path="경로 확인 불가"
            printf '%-46s  %s\n' "$library_name" "$library_path"
        done <<< "$libraries"
    fi
}

#
# 시스템 정보 수집
#

OS_NAME=$(
    awk -F= '
        /^PRETTY_NAME=/ {
            value=$2
            sub(/^"/, "", value)
            sub(/"$/, "", value)
            print value
            exit
        }
    ' /etc/os-release 2>/dev/null
)

OS_TYPE=$(detect_os_type)

CPU_MODEL=$(
    LC_ALL=C lscpu 2>/dev/null |
        awk -F: '
            /^Model name:/ {
                sub(/^[[:space:]]+/, "", $2)
                print $2
                exit
            }
        '
)

# 전체 논리 스레드 수
CPU_THREADS=$(
    nproc 2>/dev/null || true
)

# 장착된 CPU 개수(소켓 수):
# lscpu의 Socket ID에서 중복을 제거하여 실제 인식된 CPU 소켓 수를 계산
CPU_COUNT=$(
    LC_ALL=C lscpu -p=SOCKET 2>/dev/null |
        awk -F, '
            !/^#/ && $1 ~ /^[0-9]+$/ {
                print $1
            }
        ' |
        sort -u |
        wc -l |
        tr -d '[:space:]'
)

# 물리 코어 수:
# lscpu의 Core ID + Socket ID 조합에서 중복을 제거하여 계산
CPU_PHYSICAL_CORES=$(
    LC_ALL=C lscpu -p=CORE,SOCKET 2>/dev/null |
        awk -F, '
            !/^#/ {
                print $1 "," $2
            }
        ' |
        sort -u |
        wc -l |
        tr -d '[:space:]'
)

# 장착된 메모리 모듈의 용량 / 세대 / DIMM 규격을 DMI에서 수집
# 출력 형식: 용량MB|PC세대|DIMM규격
# 예: 65536|PC5|RDIMM
MEMORY_MODULE_INFO=""

# 메모리 슬롯 정보는 SMBIOS Type 17이 가장 정확합니다.
# 일반 사용자 권한으로 dmidecode 접근이 막힌 시스템에서는 먼저 직접 실행하고,
# 실패하면 sudo가 사용 가능한 경우에만 Type 17 수집을 재시도합니다.
# - passwordless sudo가 가능하면 비대화식으로 처리
# - 터미널에서 실행 중이면 필요한 경우 sudo 암호 입력을 허용
# 비대화식 환경에서 sudo 권한이 없으면 기존처럼 /proc/meminfo 총 용량 fallback을 사용합니다.
get_memory_dmi_type17() {
    local output=""

    command -v dmidecode >/dev/null 2>&1 || return 1

    output=$(dmidecode -t 17 2>/dev/null || true)
    if printf '%s\n' "$output" | grep -q '^[[:space:]]*Memory Device[[:space:]]*$'; then
        printf '%s\n' "$output"
        return 0
    fi

    if command -v sudo >/dev/null 2>&1; then
        output=$(sudo -n dmidecode -t 17 2>/dev/null || true)
        if printf '%s\n' "$output" | grep -q '^[[:space:]]*Memory Device[[:space:]]*$'; then
            printf '%s\n' "$output"
            return 0
        fi

        # stdin이 실제 터미널인 경우에만 대화형 sudo를 허용합니다.
        # 로그 파이프/자동화 환경에서는 암호 프롬프트로 멈추지 않습니다.
        if [ -t 0 ]; then
            output=$(sudo dmidecode -t 17 2>/dev/null || true)
            if printf '%s\n' "$output" | grep -q '^[[:space:]]*Memory Device[[:space:]]*$'; then
                printf '%s\n' "$output"
                return 0
            fi
        fi
    fi

    return 1
}

MEMORY_DMI_TYPE17=$(get_memory_dmi_type17 || true)

if [ -n "$MEMORY_DMI_TYPE17" ]; then
    MEMORY_MODULE_INFO=$(
        printf '%s\n' "$MEMORY_DMI_TYPE17" |
            awk '
                function trim(value) {
                    sub(/^[[:space:]]+/, "", value)
                    sub(/[[:space:]]+$/, "", value)
                    return value
                }

                function pc_generation(type, lower_type) {
                    lower_type = tolower(type)

                    if (lower_type == "ddr5") return "PC5"
                    if (lower_type == "ddr4") return "PC4"
                    if (lower_type == "ddr3") return "PC3"
                    if (lower_type == "ddr2") return "PC2"
                    if (lower_type == "ddr")  return "PC"

                    return ""
                }

                function dimm_class(detail, lower_detail) {
                    lower_detail = tolower(detail)

                    # Unregistered 안에도 registered 문자열이 포함되므로 먼저 검사합니다.
                    if (lower_detail ~ /unbuffered/ ||
                        lower_detail ~ /unregistered/ ||
                        lower_detail ~ /udimm/) {
                        return "UDIMM"
                    }

                    if (lower_detail ~ /load[- ]reduced/ ||
                        lower_detail ~ /lrdimm/) {
                        return "LRDIMM"
                    }

                    if (lower_detail ~ /registered/ ||
                        lower_detail ~ /buffered/ ||
                        lower_detail ~ /rdimm/) {
                        return "RDIMM"
                    }

                    return "DIMM"
                }

                function emit_module(    pc, dimm) {
                    if (size_mb <= 0) {
                        return
                    }

                    pc = pc_generation(memory_type)
                    dimm = dimm_class(type_detail)

                    printf "%.0f|%s|%s\n", size_mb, pc, dimm
                }

                /^[[:space:]]*Memory Device[[:space:]]*$/ {
                    if (in_device) {
                        emit_module()
                    }

                    in_device = 1
                    size_mb = 0
                    memory_type = ""
                    type_detail = ""
                    next
                }

                in_device && /^[[:space:]]*Size:[[:space:]]+[0-9]/ {
                    value = $2
                    unit = toupper($3)

                    # dmidecode 버전에 따라 64 GB 또는 64 GiB처럼
                    # SI/IEC 단위가 모두 사용될 수 있으므로 둘 다 처리합니다.
                    if (unit == "TIB" || unit == "TB") {
                        size_mb = value * 1024 * 1024
                    } else if (unit == "GIB" || unit == "GB") {
                        size_mb = value * 1024
                    } else if (unit == "MIB" || unit == "MB") {
                        size_mb = value
                    } else if (unit == "KIB" || unit == "KB") {
                        size_mb = value / 1024
                    }
                    next
                }

                in_device && /^[[:space:]]*Type:[[:space:]]*/ {
                    line = $0
                    sub(/^[[:space:]]*Type:[[:space:]]*/, "", line)
                    memory_type = trim(line)
                    next
                }

                in_device && /^[[:space:]]*Type Detail:[[:space:]]*/ {
                    line = $0
                    sub(/^[[:space:]]*Type Detail:[[:space:]]*/, "", line)
                    type_detail = trim(line)
                    next
                }

                END {
                    if (in_device) {
                        emit_module()
                    }
                }
            '
    )
fi

MEMORY_CONFIGURATION=""
MEMORY_TOTAL=""

if [ -n "$MEMORY_MODULE_INFO" ]; then
    # 용량 + PC 세대 + DIMM 규격이 동일한 모듈별 장착 개수를 표시합니다.
    # 서로 다른 구성이 있으면 한 구성당 한 줄로 출력합니다.
    # 예:
    #   64GB PC5 RDIMM * 4EA
    #   32GB PC5 RDIMM * 4EA
    MEMORY_CONFIGURATION=$(
        printf '%s\n' "$MEMORY_MODULE_INFO" |
            sort -t'|' -k1,1nr -k2,2 -k3,3 |
            uniq -c |
            awk '
                function human_size(mb) {
                    if (mb >= 1048576 && mb % 1048576 == 0) {
                        return (mb / 1048576) "TB"
                    } else if (mb >= 1024 && mb % 1024 == 0) {
                        return (mb / 1024) "GB"
                    }
                    return mb "MB"
                }

                {
                    count = $1
                    record = $2

                    split(record, fields, "|")
                    size_mb = fields[1]
                    pc = fields[2]
                    dimm = fields[3]

                    description = human_size(size_mb)

                    if (pc != "") {
                        description = description " " pc
                    }

                    # RDIMM / UDIMM / LRDIMM을 확인하지 못한 경우
                    # DMI 수집 단계에서 DIMM으로 저장됩니다.
                    if (dimm == "") {
                        dimm = "DIMM"
                    }

                    description = description " " dimm
                    printf "%s * %dEA\n", description, count
                }
            '
    )

    # 개별 모듈 용량의 합계를 실제 장착 메모리 총 용량으로 표시
    MEMORY_TOTAL=$(
        printf '%s\n' "$MEMORY_MODULE_INFO" |
            awk -F'|' '
                {
                    total_mb += $1
                }

                END {
                    if (total_mb >= 1048576 && total_mb % 1048576 == 0) {
                        printf "%gTB", total_mb / 1048576
                    } else if (total_mb >= 1024 && total_mb % 1024 == 0) {
                        printf "%gGB", total_mb / 1024
                    } else if (total_mb > 0) {
                        printf "%gMB", total_mb
                    }
                }
            '
    )
fi

# DMI 정보를 읽지 못하면 총 용량만 OS 인식 용량을 4GB 단위로 올려 표시
# 이 경우 개별 DIMM 구성 / 세대 / 규격은 알 수 없으므로 Memory Configuration은 확인 불가로 표시
if [ -z "$MEMORY_TOTAL" ] && [ -r /proc/meminfo ]; then
    MEMORY_TOTAL=$(
        awk '
            /^MemTotal:/ {
                gib = $2 / 1024 / 1024
                installed = int((gib + 3.999) / 4) * 4
                printf "%dGB", installed
                exit
            }
        ' /proc/meminfo
    )
fi

BOARD_VENDOR=$(
    read_dmi /sys/class/dmi/id/board_vendor
)

BOARD_NAME=$(
    read_dmi /sys/class/dmi/id/board_name
)

BIOS_VERSION=$(
    read_dmi /sys/class/dmi/id/bios_version
)

BIOS_DATE=$(
    read_dmi /sys/class/dmi/id/bios_date
)

MAINBOARD=$(
    printf '%s %s' "$BOARD_VENDOR" "$BOARD_NAME" |
        xargs
)

SERVER_BAREBONE_MODEL=$(
    detect_server_barebone_model
)

[ -n "$OS_NAME" ] ||
    OS_NAME="확인 불가"

[ -n "$CPU_MODEL" ] ||
    CPU_MODEL="확인 불가"

[ -n "$CPU_THREADS" ] ||
    CPU_THREADS="확인 불가"

# CPU 모델명과 장착 CPU 개수를 한 줄로 표시합니다.
# 1 CPU: 모델명만 표시
# 2 CPU 이상: "모델명 * 2EA" 형식으로 표시
CPU_MODEL_COUNT="$CPU_MODEL"

if [[ "$CPU_COUNT" =~ ^[1-9][0-9]*$ ]] && [ "$CPU_COUNT" -gt 1 ]; then
    CPU_MODEL_COUNT="${CPU_MODEL} * ${CPU_COUNT}EA"
fi

if ! [[ "$CPU_PHYSICAL_CORES" =~ ^[1-9][0-9]*$ ]]; then
    CPU_PHYSICAL_CORES="확인 불가"
fi

[ -n "$MEMORY_CONFIGURATION" ] ||
    MEMORY_CONFIGURATION="확인 불가"

[ -n "$MEMORY_TOTAL" ] ||
    MEMORY_TOTAL="확인 불가"

[ -n "$SERVER_BAREBONE_MODEL" ] ||
    SERVER_BAREBONE_MODEL="확인 불가"

[ -n "$MAINBOARD" ] ||
    MAINBOARD="확인 불가"

[ -n "$BIOS_VERSION" ] ||
    BIOS_VERSION="확인 불가"

if [ -n "$BIOS_DATE" ]; then
    BIOS_INFO="$BIOS_VERSION ($BIOS_DATE)"
else
    BIOS_INFO="$BIOS_VERSION"
fi

#
# 시스템 정보 출력
#

print_section "시스템 정보"

print_item "CPU Model / Count" "$CPU_MODEL_COUNT"
print_item \
    "Total CPU Cores / Threads" \
    "$CPU_PHYSICAL_CORES / $CPU_THREADS"
print_multiline_item "Memory Configuration" "$MEMORY_CONFIGURATION"
print_item "Total Memory Size" "$MEMORY_TOTAL"
print_item "System / Barebone Model" "$SERVER_BAREBONE_MODEL"
print_item "Mainboard" "$MAINBOARD"
print_item "BIOS Version" "$BIOS_INFO"

#
# OS 상세 정보
#

print_section "OS 상세 정보"

print_item "OS Type" "$OS_TYPE"

if command -v lsb_release >/dev/null 2>&1; then
    OS_DESCRIPTION=$(lsb_release -ds 2>/dev/null)
    OS_DESCRIPTION=${OS_DESCRIPTION#\"}
    OS_DESCRIPTION=${OS_DESCRIPTION%\"}

    print_item "OS Version" "$OS_DESCRIPTION"
    print_item "Codename" "$(lsb_release -cs 2>/dev/null)"
elif [ -r /etc/os-release ]; then
    OS_DESCRIPTION=$(
        awk -F= '
            /^PRETTY_NAME=/ {
                value=$2
                sub(/^"/, "", value)
                sub(/"$/, "", value)
                print value
                exit
            }
        ' /etc/os-release
    )

    OS_CODENAME=$(
        awk -F= '
            /^(VERSION_CODENAME|UBUNTU_CODENAME)=/ {
                value=$2
                sub(/^"/, "", value)
                sub(/"$/, "", value)
                print value
                exit
            }
        ' /etc/os-release
    )

    [ -n "$OS_DESCRIPTION" ] || OS_DESCRIPTION="확인 불가"
    [ -n "$OS_CODENAME" ] || OS_CODENAME="n/a"

    print_item "OS Version" "$OS_DESCRIPTION"
    print_item "Codename" "$OS_CODENAME"
else
    echo "OS 상세 정보를 확인할 수 없습니다."
fi

print_item "Kernel" "$(uname -r)"
print_item "Architecture" "$(uname -m)"

#
# 디스크 / 파티션 / 마운트 정보 (트리 형식)
#

print_section "디스크 정보"

if command -v lsblk >/dev/null 2>&1; then
    # lsblk --pairs 형식의 KEY="VALUE" 항목에서 값을 꺼냅니다.
    # 공백이나 특수문자는 lsblk가 \xNN 형태로 이스케이프하므로
    # printf %b를 사용해 원래 문자열로 복원합니다.
    get_lsblk_value() {
        local line="$1"
        local key="$2"
        local value=""

        if [[ "$line" =~ (^|[[:space:]])${key}=\"([^\"]*)\" ]]; then
            value=${BASH_REMATCH[2]}
            printf '%b' "$value"
        fi
    }

    # lsblk -b에서 받은 바이트 값을 제조사 표기 기준(SI)으로 변환합니다.
    # 예: 7680000000000 -> 7.68TB, 1000000000 -> 1GB
    # 소수점은 최대 두 자리까지 표시하고 불필요한 0은 제거합니다.
    format_disk_size() {
        local bytes="$1"

        if ! [[ "$bytes" =~ ^[0-9]+$ ]]; then
            printf '%s' "${bytes:-$UNKNOWN}"
            return
        fi

        awk -v bytes="$bytes" '
            function trim(value) {
                sub(/0$/, "", value)
                sub(/0$/, "", value)
                sub(/\.$/, "", value)
                return value
            }

            BEGIN {
                if (bytes >= 1000000000000) {
                    printf "%sTB", trim(sprintf("%.2f", bytes / 1000000000000))
                } else if (bytes >= 1000000000) {
                    printf "%sGB", trim(sprintf("%.2f", bytes / 1000000000))
                } else if (bytes >= 1000000) {
                    printf "%sMB", trim(sprintf("%.2f", bytes / 1000000))
                } else if (bytes >= 1000) {
                    printf "%sKB", trim(sprintf("%.2f", bytes / 1000))
                } else {
                    printf "%dB", bytes
                }
            }
        '
    }

    # 블록 장치의 실제 크기를 바이트 단위로 읽습니다.
    # /sys/class/block/<장치>/size 값은 512-byte sector 개수이므로
    # 512를 곱해 정확한 byte 크기로 변환합니다.
    # sysfs를 읽지 못하면 lsblk --bytes 값을 fallback으로 사용합니다.
    get_block_size_bytes() {
        local block_name="$1"
        local sectors=""
        local bytes=""

        if [ -r "/sys/class/block/${block_name}/size" ]; then
            sectors=$(cat "/sys/class/block/${block_name}/size" 2>/dev/null || true)

            if [[ "$sectors" =~ ^[0-9]+$ ]]; then
                awk -v sectors="$sectors" 'BEGIN { printf "%.0f", sectors * 512 }'
                return
            fi
        fi

        bytes=$(
            lsblk --bytes --nodeps --noheadings --output SIZE "/dev/${block_name}" \
                2>/dev/null | tr -d '[:space:]'
        )

        if [[ "$bytes" =~ ^[0-9]+$ ]]; then
            printf '%s' "$bytes"
        fi
    }

    # Broadcom / LSI MegaRAID 및 Dell PERC 계열 관리 CLI를 찾습니다.
    # StorCLI와 PercCLI는 공통 CLI 문법을 사용하므로 동일한 수집 로직으로 처리합니다.
    # RAID/HBA 뒤의 JBOD 디스크는 Linux에서 /dev/sdX + SCSI로만 보일 수 있어
    # 실제 물리 인터페이스(NVMe/SAS/SATA)는 컨트롤러 관리 정보가 가장 정확합니다.
    find_storcli_command() {
        local candidate=""
        local resolved=""

        for candidate in storcli64 storcli storcli2 perccli64 perccli; do
            resolved=$(command -v "$candidate" 2>/dev/null || true)
            if [ -n "$resolved" ]; then
                printf '%s' "$resolved"
                return
            fi
        done

        for candidate in \
            /opt/MegaRAID/storcli/storcli64 \
            /opt/MegaRAID/storcli/storcli \
            /opt/MegaRAID/storcli2/storcli2 \
            /opt/MegaRAID/perccli/perccli64 \
            /opt/MegaRAID/perccli/perccli \
            /opt/dell/perccli/perccli64 \
            /opt/dell/perccli/perccli \
            /usr/local/sbin/storcli64 \
            /usr/local/sbin/perccli64 \
            /usr/sbin/storcli64 \
            /usr/sbin/perccli64
        do
            if [ -x "$candidate" ]; then
                printf '%s' "$candidate"
                return
            fi
        done
    }

    # StorCLI의 Drive Summary에서 Linux 블록 장치의 모델명을 실제 물리 디스크 행과
    # 매칭하여 NVMe / SAS / SATA 인터페이스를 확인합니다.
    #
    # MegaRAID JBOD에서는 Linux HCTL의 Target 값과 StorCLI DID가 일치하지 않을 수 있습니다.
    # 예: Linux HCTL 0:2:0:0, StorCLI DID 8
    # 따라서 HCTL -> DID 추정은 사용하지 않고 모델명 매칭을 우선합니다.
    get_storcli_disk_type() {
        local disk_model="$1"
        local result=""
        local result_count=0
        local drive_count=0
        local single_drive_type=""

        [ -n "${STORCLI_DRIVE_SUMMARY:-}" ] || return

        # 1) lsblk/udev에서 보이는 모델명이 StorCLI의 전체 모델명 앞부분인 경우가 많으므로
        #    공백/기호를 제거한 문자열로 부분 매칭합니다.
        if [ -n "$disk_model" ]; then
            result=$(
                printf '%s\n' "$STORCLI_DRIVE_SUMMARY" |
                    awk -v model="$disk_model" '
                        function normalize(value, normalized) {
                            normalized = toupper(value)
                            gsub(/[^[:alnum:]]/, "", normalized)
                            return normalized
                        }

                        BEGIN {
                            wanted = normalize(model)
                        }

                        $1 ~ /^[0-9]+:[0-9]+$/ && $2 ~ /^[0-9]+$/ {
                            normalized_line = normalize($0)

                            if (wanted != "" && index(normalized_line, wanted) > 0) {
                                for (i = 1; i <= NF; i++) {
                                    value = toupper($i)

                                    if (value == "NVME") {
                                        print "NVMe"
                                    } else if (value == "SAS") {
                                        print "SAS"
                                    } else if (value == "SATA") {
                                        print "SATA"
                                    }
                                }
                            }
                        }
                    ' |
                    sort -u
            )

            result_count=$(printf '%s\n' "$result" | awk 'NF { count++ } END { print count + 0 }')

            if [ "$result_count" -eq 1 ]; then
                printf '%s' "$result"
                return
            fi
        fi

        # 2) 컨트롤러에 물리 디스크가 정확히 1개뿐이면 모델명이 일부 다르게 노출되어도
        #    해당 행의 인터페이스를 안전하게 사용할 수 있습니다.
        drive_count=$(
            printf '%s\n' "$STORCLI_DRIVE_SUMMARY" |
                awk '$1 ~ /^[0-9]+:[0-9]+$/ && $2 ~ /^[0-9]+$/ { count++ }
                     END { print count + 0 }'
        )

        if [ "$drive_count" -eq 1 ]; then
            single_drive_type=$(
                printf '%s\n' "$STORCLI_DRIVE_SUMMARY" |
                    awk '
                        $1 ~ /^[0-9]+:[0-9]+$/ && $2 ~ /^[0-9]+$/ {
                            for (i = 1; i <= NF; i++) {
                                value = toupper($i)

                                if (value == "NVME") {
                                    print "NVMe"
                                    exit
                                } else if (value == "SAS") {
                                    print "SAS"
                                    exit
                                } else if (value == "SATA") {
                                    print "SATA"
                                    exit
                                }
                            }
                        }
                    '
            )

            [ -n "$single_drive_type" ] && printf '%s' "$single_drive_type"
        fi
    }

    # udev에서 실제 bus 정보가 노출되는 장비를 위한 fallback입니다.
    # ID_BUS=scsi만 있는 RAID/JBOD 장비는 실제 NVMe/SAS/SATA를 뜻하지 않으므로 SCSI로 단정하지 않습니다.
    get_udev_disk_type() {
        local disk_name="$1"
        local udev_info=""
        local id_bus=""

        command -v udevadm >/dev/null 2>&1 || return

        udev_info=$(
            udevadm info --query=property --name="/dev/${disk_name}" 2>/dev/null || true
        )

        id_bus=$(
            printf '%s\n' "$udev_info" |
                awk -F= '$1 == "ID_BUS" { print tolower($2); exit }'
        )

        case "$id_bus" in
            nvme) printf '%s' "NVMe" ;;
            sata|ata) printf '%s' "SATA" ;;
            sas) printf '%s' "SAS" ;;
            usb) printf '%s' "USB" ;;
            virtio) printf '%s' "VirtIO" ;;
            # scsi는 RAID/HBA translation일 수 있으므로 여기서는 출력하지 않습니다.
        esac
    }

    # 디스크 이름, lsblk 전송 방식, HCTL, sysfs subsystem 정보를 종합하여
    # 실제 디스크 인터페이스를 최대한 정확하게 판별합니다.
    get_disk_type() {
        local disk_name="$1"
        local disk_model="$2"
        local transport="$3"
        local hctl="$4"
        local subsystems="$5"
        local detected=""
        local driver_name=""

        case "$disk_name" in
            nvme*)
                printf '%s' "NVMe"
                return
                ;;
            mmcblk*)
                printf '%s' "MMC"
                return
                ;;
        esac

        # lsblk가 실제 transport를 제공하면 가장 먼저 사용합니다.
        case "${transport,,}" in
            nvme)   printf '%s' "NVMe"; return ;;
            sata|ata) printf '%s' "SATA"; return ;;
            sas)    printf '%s' "SAS"; return ;;
            usb)    printf '%s' "USB"; return ;;
            virtio) printf '%s' "VirtIO"; return ;;
            scsi)   printf '%s' "SCSI"; return ;;
        esac

        # direct-attached 장치에서 subsystem이 실제 프로토콜을 알려주는 경우를 확인합니다.
        case ":${subsystems,,}:" in
            *:nvme:*) printf '%s' "NVMe"; return ;;
            *:ata:*)  printf '%s' "SATA"; return ;;
            *:sas:*|*:sas_device:*|*:sas_phy:*) printf '%s' "SAS"; return ;;
            *:virtio:*) printf '%s' "VirtIO"; return ;;
        esac

        driver_name=$(
            readlink -f "/sys/class/block/${disk_name}/device/driver" 2>/dev/null |
                awk -F/ 'NF { print $NF }'
        )

        # MegaRAID/9560-16i 등의 JBOD 장치는 Linux에서 scsi로만 보일 수 있습니다.
        # 이 경우 StorCLI의 DID/Intf를 통해 NVMe/SAS/SATA를 판별합니다.
        if [ "$driver_name" = "megaraid_sas" ] ||
           [[ ":${subsystems,,}:" == *":scsi:"* ]]; then
            detected=$(get_storcli_disk_type "$disk_model")
            if [ -n "$detected" ]; then
                printf '%s' "$detected"
                return
            fi

        fi

        detected=$(get_udev_disk_type "$disk_name")
        if [ -n "$detected" ]; then
            printf '%s' "$detected"
            return
        fi

        # 실제 물리 인터페이스를 확인하지 못한 경우 잘못 추측하지 않습니다.
        printf '%s' "-"
    }

    # StorCLI Drive Summary는 디스크마다 반복 호출하지 않고 한 번만 읽어 캐시합니다.
    STORCLI_CMD=$(find_storcli_command)
    STORCLI_DRIVE_SUMMARY=""

    if [ -n "$STORCLI_CMD" ]; then
        STORCLI_DRIVE_SUMMARY=$(
            "$STORCLI_CMD" /call /eall /sall show 2>/dev/null || true
        )
    fi

    # Intel VROC/RST 및 Linux mdraid 구성에서는 물리 멤버 디스크가 lsblk 트리에
    # 그대로 노출되어 같은 RAID Volume이 각 멤버 아래에 반복 표시될 수 있습니다.
    # 실제 데이터 용량이 있는 md 장치만 RAID Volume으로 취급하고, 그 Volume의
    # slave 디스크는 디스크 정보에서 숨겨 RAID 정보의 ARRAY MEMBER에서만 표시합니다.
    VISIBLE_MD_VOLUMES=()
    declare -A VISIBLE_MD_SET=()
    declare -A RAID_MEMBER_DISK_SET=()

    for md_path in /sys/block/md*; do
        [ -d "$md_path/md" ] || continue

        md_name=${md_path##*/}
        md_sectors=$(cat "$md_path/size" 2>/dev/null || true)

        # IMSM/VROC metadata container처럼 0B인 md 장치는 실제 데이터 Volume이 아니므로 제외합니다.
        if ! [[ "$md_sectors" =~ ^[0-9]+$ ]] || [ "$md_sectors" -le 0 ]; then
            continue
        fi

        VISIBLE_MD_VOLUMES+=("$md_name")
        VISIBLE_MD_SET["$md_name"]=1

        for md_slave in "$md_path"/slaves/*; do
            [ -e "$md_slave" ] || continue
            RAID_MEMBER_DISK_SET["${md_slave##*/}"]=1
        done
    done

    # md RAID Volume의 표시용 모델명을 정합니다. mdadm이 플랫폼을 알려주면
    # VROC/RST를 구분하고, 그렇지 않으면 멤버의 isw_raid_member 여부를 보조로 사용합니다.
    MD_PLATFORM_INFO=""
    if command -v mdadm >/dev/null 2>&1; then
        MD_PLATFORM_INFO=$(mdadm --detail-platform 2>/dev/null || true)
    fi

    get_md_volume_model() {
        local md_name="$1"
        local slave=""
        local slave_name=""

        if printf '%s\n' "$MD_PLATFORM_INFO" | grep -Eqi 'VROC|Virtual RAID on CPU'; then
            printf '%s' "Intel VROC RAID Volume"
            return
        fi

        if printf '%s\n' "$MD_PLATFORM_INFO" | grep -Eqi 'IMSM|Intel.*Matrix|Intel.*RST'; then
            printf '%s' "Intel RST/RSTe RAID Volume"
            return
        fi

        for slave in /sys/block/"${md_name}"/slaves/*; do
            [ -e "$slave" ] || continue
            slave_name=${slave##*/}

            if [ "${BLOCK_FSTYPE[$slave_name]:-}" = "isw_raid_member" ]; then
                printf '%s' "Intel RAID Volume"
                return
            fi
        done

        printf '%s' "Linux Software RAID Volume"
    }

    # /sys/block에서 실제 하드웨어 디스크만 선택합니다.
    # loop, ram, zram, 광학 드라이브 등의 가상/특수 장치는 제외합니다.
    PHYSICAL_DISKS=()
    declare -A PHYSICAL_DISK_SET=()

    for block_path in /sys/block/*; do
        [ -e "$block_path" ] || continue
        [ -e "$block_path/device" ] || continue

        block_name=${block_path##*/}

        case "$block_name" in
            loop*|ram*|zram*|sr*|fd*)
                continue
                ;;
        esac

        PHYSICAL_DISKS+=("/dev/$block_name")
        PHYSICAL_DISK_SET["$block_name"]=1
    done

    if [ "${#PHYSICAL_DISKS[@]}" -gt 0 ]; then
        declare -A BLOCK_PARENT=()
        declare -A BLOCK_TYPE=()
        declare -A BLOCK_MODEL=()
        declare -A BLOCK_SIZE=()
        declare -A BLOCK_TRAN=()
        declare -A BLOCK_HCTL=()
        declare -A BLOCK_SUBSYSTEMS=()
        declare -A BLOCK_FSTYPE=()
        declare -A BLOCK_MOUNTPOINTS=()
        declare -A BLOCK_HAS_CHILD=()
        declare -A BLOCK_CHILDREN=()
        declare -A BLOCK_ORDER_SET=()
        declare -A BLOCK_CHILD_SEEN=()
        BLOCK_ORDER=()

        # util-linux 2.37부터는 한 장치의 모든 마운트 지점을 제공하는
        # MOUNTPOINTS 열을 사용할 수 있습니다. Ubuntu 20.04 등에 포함된
        # 구버전 lsblk에는 이 열이 없으므로 기존 MOUNTPOINT 열로 자동 전환합니다.
        LSBLK_MOUNT_COLUMN="MOUNTPOINTS"
        if ! LC_ALL=C lsblk -P -o NAME,MOUNTPOINTS >/dev/null 2>&1; then
            LSBLK_MOUNT_COLUMN="MOUNTPOINT"
        fi

        LSBLK_OUTPUT_COLUMNS="NAME,PKNAME,TYPE,MODEL,TRAN,HCTL,SUBSYSTEMS,FSTYPE,${LSBLK_MOUNT_COLUMN}"
        LSBLK_PAIRS_OUTPUT=$(
            LC_ALL=C lsblk -P -o "$LSBLK_OUTPUT_COLUMNS" 2>/dev/null || true
        )

        while IFS= read -r block_line; do
            [ -n "$block_line" ] || continue

            name=$(get_lsblk_value "$block_line" "NAME")
            [ -n "$name" ] || continue

            parent=$(get_lsblk_value "$block_line" "PKNAME")
            type=$(get_lsblk_value "$block_line" "TYPE")
            model=$(get_lsblk_value "$block_line" "MODEL")
            size_bytes=$(get_block_size_bytes "$name")
            size=$(format_disk_size "$size_bytes")
            transport=$(get_lsblk_value "$block_line" "TRAN")
            hctl=$(get_lsblk_value "$block_line" "HCTL")
            subsystems=$(get_lsblk_value "$block_line" "SUBSYSTEMS")
            fstype=$(get_lsblk_value "$block_line" "FSTYPE")
            mountpoints=$(get_lsblk_value "$block_line" "$LSBLK_MOUNT_COLUMN")

            # MODEL의 앞뒤 공백과 최신 lsblk MOUNTPOINTS의 여러 줄을 정리합니다.
            # 구버전의 MOUNTPOINT 값은 그대로 저장됩니다.
            model=$(printf '%s' "$model" |
                sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
            mountpoints=${mountpoints//$'\n'/, }

            if [ -z "${BLOCK_ORDER_SET[$name]:-}" ]; then
                BLOCK_ORDER+=("$name")
                BLOCK_ORDER_SET["$name"]=1
            fi

            BLOCK_PARENT["$name"]="$parent"
            BLOCK_TYPE["$name"]="$type"
            BLOCK_MODEL["$name"]="$model"
            BLOCK_SIZE["$name"]="$size"
            BLOCK_TRAN["$name"]="$transport"
            BLOCK_HCTL["$name"]="$hctl"
            BLOCK_SUBSYSTEMS["$name"]="$subsystems"
            BLOCK_FSTYPE["$name"]="$fstype"
            BLOCK_MOUNTPOINTS["$name"]="$mountpoints"

            if [ -n "$parent" ]; then
                BLOCK_HAS_CHILD["$parent"]=1
                child_key="${parent}|${name}"

                # md RAID처럼 하나의 장치가 여러 parent 아래 반복되는 lsblk 출력에서도
                # 같은 parent-child 관계는 한 번만 저장합니다.
                if [ -z "${BLOCK_CHILD_SEEN[$child_key]:-}" ]; then
                    if [ -n "${BLOCK_CHILDREN[$parent]:-}" ]; then
                        BLOCK_CHILDREN["$parent"]+=$'\n'
                    fi

                    BLOCK_CHILDREN["$parent"]+="$name"
                    BLOCK_CHILD_SEEN["$child_key"]=1
                fi
            fi
        # 전체 lsblk 결과를 읽은 뒤, 아래 출력 단계에서
        # 실제 물리 디스크에 속한 항목만 선별합니다.
        done <<< "$LSBLK_PAIRS_OUTPUT"

        # 탭은 빈 열을 읽을 때 합쳐질 수 있으므로 비공백 구분자를 사용합니다.
        DISK_TABLE_SEPARATOR=$'\x1f'
        DISK_TABLE_ROWS=()
        DISK_TABLE_ROWS+=(
            "DISK / PARTITION${DISK_TABLE_SEPARATOR}"\
"DISK MODEL${DISK_TABLE_SEPARATOR}"\
"DISK SIZE${DISK_TABLE_SEPARATOR}"\
"DISK TYPE${DISK_TABLE_SEPARATOR}"\
"FILE SYSTEM${DISK_TABLE_SEPARATOR}"\
"MOUNT POINT${DISK_TABLE_SEPARATOR}"\
"PART SIZE"
        )

        # 물리 디스크를 부모로, 파티션/LVM/암호화 장치를 자식으로 출력합니다.
        # 모델명과 디스크 전체 크기/타입은 최상위 물리 디스크 행에만 표시합니다.
        append_disk_tree_rows() {
            local node="$1"
            local prefix="$2"
            local connector="$3"
            local is_root="$4"
            local display_name=""
            local disk_model=""
            local disk_size=""
            local disk_type=""
            local disk_transport=""
            local disk_hctl=""
            local disk_subsystems=""
            local file_system=""
            local mount_point=""
            local part_size=""
            local child_list=""
            local child=""
            local child_connector=""
            local child_prefix=""
            local child_index=0
            local child_count=0
            local -a children=()

            display_name="${prefix}${connector}/dev/${node}"
            file_system=${BLOCK_FSTYPE[$node]:-}
            mount_point=${BLOCK_MOUNTPOINTS[$node]:-}

            if [ "$is_root" -eq 1 ]; then
                disk_size=${BLOCK_SIZE[$node]:-}

                if [ -n "${VISIBLE_MD_SET[$node]:-}" ]; then
                    # OS가 실제 사용하는 md RAID Volume은 물리 멤버 대신 하나의 논리 디스크로 표시합니다.
                    disk_model=$(get_md_volume_model "$node")
                    disk_type="RAID"
                else
                    disk_model=${BLOCK_MODEL[$node]:-}
                    disk_transport=${BLOCK_TRAN[$node]:-}
                    disk_hctl=${BLOCK_HCTL[$node]:-}
                    disk_subsystems=${BLOCK_SUBSYSTEMS[$node]:-}
                    disk_type=$(get_disk_type "$node" "$disk_model" "$disk_transport" "$disk_hctl" "$disk_subsystems")

                    # 하드웨어 RAID Virtual Disk 모델명이 명확한 경우 RAID로 표시합니다.
                    if [ "$disk_type" = "-" ] &&
                       printf '%s\n' "$disk_model" | grep -Eqi 'MegaRAID|PERC|PIKE|RAID[[:space:]_-]*Virtual|Virtual[[:space:]_-]*Disk'; then
                        disk_type="RAID"
                    fi
                fi

                part_size=""
            else
                # 자식 행에서는 물리 디스크 정보 열을 비워 중복 표시하지 않습니다.
                disk_model=""
                disk_size=""
                disk_type=""
                part_size=${BLOCK_SIZE[$node]:-}
            fi

            [ -n "$disk_model" ] || disk_model=""
            [ -n "$disk_size" ] || disk_size=""
            [ -n "$disk_type" ] || disk_type=""
            [ -n "$file_system" ] || file_system="-"
            [ -n "$mount_point" ] || mount_point="-"
            [ -n "$part_size" ] || part_size="-"

            DISK_TABLE_ROWS+=(
                "${display_name}${DISK_TABLE_SEPARATOR}"\
"${disk_model}${DISK_TABLE_SEPARATOR}"\
"${disk_size}${DISK_TABLE_SEPARATOR}"\
"${disk_type}${DISK_TABLE_SEPARATOR}"\
"${file_system}${DISK_TABLE_SEPARATOR}"\
"${mount_point}${DISK_TABLE_SEPARATOR}"\
"${part_size}"
            )

            child_list=${BLOCK_CHILDREN[$node]:-}
            [ -n "$child_list" ] || return

            while IFS= read -r child; do
                [ -n "$child" ] && children+=("$child")
            done <<< "$child_list"

            child_count=${#children[@]}

            # 현재 노드가 마지막 자식이면 아래 단계는 공백으로,
            # 마지막 자식이 아니면 수직선으로 이어서 트리 구조를 표현합니다.
            if [ -z "$connector" ]; then
                child_prefix="$prefix"
            elif [ "$connector" = "└─" ]; then
                child_prefix="${prefix}  "
            else
                child_prefix="${prefix}│ "
            fi

            for child_index in "${!children[@]}"; do
                if [ "$child_index" -eq $((child_count - 1)) ]; then
                    child_connector="└─"
                else
                    child_connector="├─"
                fi

                append_disk_tree_rows \
                    "${children[$child_index]}" \
                    "$child_prefix" \
                    "$child_connector" \
                    0
            done
        }

        # lsblk 순서를 유지하면서 최상위 디스크를 출력합니다.
        # md RAID에 속한 물리 멤버는 숨기고 실제 데이터 md Volume을 루트로 승격합니다.
        declare -A DISK_ROOT_PRINTED=()

        for name in "${BLOCK_ORDER[@]}"; do
            [ -z "${DISK_ROOT_PRINTED[$name]:-}" ] || continue

            if [ -n "${PHYSICAL_DISK_SET[$name]:-}" ]; then
                # VROC/RST/mdraid의 실제 멤버 디스크는 RAID 상세 ARRAY MEMBER에서만 표시합니다.
                [ -z "${RAID_MEMBER_DISK_SET[$name]:-}" ] || continue

                [ "${BLOCK_TYPE[$name]:-}" = "disk" ] || continue
                append_disk_tree_rows "$name" "" "" 1
                DISK_ROOT_PRINTED["$name"]=1
                continue
            fi

            if [ -n "${VISIBLE_MD_SET[$name]:-}" ]; then
                append_disk_tree_rows "$name" "" "" 1
                DISK_ROOT_PRINTED["$name"]=1
            fi
        done

        # 일부 lsblk 버전/옵션에서 md root가 BLOCK_ORDER에 나타나지 않는 경우도 보완합니다.
        for name in "${VISIBLE_MD_VOLUMES[@]}"; do
            [ -z "${DISK_ROOT_PRINTED[$name]:-}" ] || continue
            [ -n "${BLOCK_SIZE[$name]:-}" ] || continue

            append_disk_tree_rows "$name" "" "" 1
            DISK_ROOT_PRINTED["$name"]=1
        done

        if [ "${#DISK_TABLE_ROWS[@]}" -gt 1 ]; then
            # column 명령 설치 여부와 관계없이 열 너비를 계산해 정렬합니다.
            DISK_COLUMN_WIDTHS=(0 0 0 0 0 0 0)

            for table_row in "${DISK_TABLE_ROWS[@]}"; do
                IFS="$DISK_TABLE_SEPARATOR" read -r \
                    col0 col1 col2 col3 col4 col5 col6 <<< "$table_row"
                table_columns=(
                    "$col0" "$col1" "$col2" "$col3"
                    "$col4" "$col5" "$col6"
                )

                for column_index in "${!table_columns[@]}"; do
                    column_width=$(display_width "${table_columns[$column_index]}")

                    if [ "$column_width" -gt                          "${DISK_COLUMN_WIDTHS[$column_index]}" ]; then
                        DISK_COLUMN_WIDTHS[$column_index]=$column_width
                    fi
                done
            done

            table_row_index=0

            for table_row in "${DISK_TABLE_ROWS[@]}"; do
                IFS="$DISK_TABLE_SEPARATOR" read -r \
                    col0 col1 col2 col3 col4 col5 col6 <<< "$table_row"
                table_columns=(
                    "$col0" "$col1" "$col2" "$col3"
                    "$col4" "$col5" "$col6"
                )

                for column_index in "${!table_columns[@]}"; do
                    column_value=${table_columns[$column_index]}

                    if [ "$column_index" -eq 6 ]; then
                        printf '%s\n' "$column_value"
                    else
                        column_width=$(display_width "$column_value")
                        padding=$((
                            DISK_COLUMN_WIDTHS[$column_index] -
                            column_width + 2
                        ))
                        printf '%s%*s' "$column_value" "$padding" ""
                    fi
                done

                # 헤더 아래에 구분선을 출력합니다.
                if [ "$table_row_index" -eq 0 ]; then
                    separator_width=0

                    for column_index in "${!DISK_COLUMN_WIDTHS[@]}"; do
                        separator_width=$((
                            separator_width +
                            DISK_COLUMN_WIDTHS[$column_index]
                        ))

                        if [ "$column_index" -lt 6 ]; then
                            separator_width=$((separator_width + 2))
                        fi
                    done

                    printf '%*s\n' "$separator_width" "" |
                        tr ' ' '-'
                fi

                table_row_index=$((table_row_index + 1))
            done
        else
            echo "표시할 디스크 또는 파티션이 없습니다."
        fi
    else
        echo "실제 디스크를 찾을 수 없습니다."
    fi
else
    echo "lsblk: 미설치 또는 실행 불가"
fi


#
# RAID 정보
#

print_section "RAID 정보"

# RAID 컨트롤러/관리 방식은 서로 배타적으로 선택하지 않고 모두 탐지합니다.
# 예: ASUS PIKE / Broadcom MegaRAID + Intel VROC가 동시에 장착된 경우
# 두 컨트롤러를 각각 별도 요약/상세 정보로 출력합니다.
#
# 탐지 순서:
#   1) Broadcom / LSI / Avago MegaRAID / ASUS PIKE(StorCLI) / Dell PERC(PercCLI)
#   2) Intel RST/RSTe/VROC 및 Linux Software RAID (mdadm)
#   3) AMD RAIDXpert2 (rcadm)
#   4) LSI SAS3 / 일부 ASUS PIKE HBA/IR (sas3ircu)
#   5) 관리 도구에서 확인하지 못한 PCI RAID/SAS 컨트롤러 (lspci)
#
# 관리 도구로 확인된 컨트롤러와 동일 계열의 PCI 장치는 중복 출력하지 않습니다.
# 실제 구성을 확인할 수 없는 경우에는 임의로 RAID Level을 추측하지 않습니다.

RAID_DETAIL_ROWS=()
RAID_DETAIL_SEPARATOR=$'\x1f'

RAID_ENTRY_CONTROLLERS=()
RAID_ENTRY_PHYSICAL_DRIVES=()
RAID_ENTRY_VOLUMES=()
RAID_ENTRY_DETAILS=()
RAID_ENTRY_SOURCES=()

RAID_HAVE_STORCLI=0
RAID_HAVE_MD=0
RAID_HAVE_RCADM=0
RAID_HAVE_SAS3=0

normalize_megaraid_model() {
    local model="$1"

    # StorCLI System Overview에서는 예: MegaRAID9560-16i8GB 처럼
    # 모델명과 캐시 용량이 붙어 출력되는 경우가 있습니다.
    model=$(printf '%s' "$model" |
        sed -E 's/[[:space:]]+$//; s/[0-9]+GB$//; s/^MegaRAID/MegaRAID /')

    case "$model" in
        Dell*PERC*|Dell*Perc*|Dell*perc*) printf '%s' "$model" ;;
        *PERC*|*Perc*|*perc*) printf 'Dell %s' "$model" ;;
        MegaRAID*) printf 'Broadcom %s' "$model" ;;
        *PIKE*|*Pike*|*pike*) printf '%s' "$model" ;;
        *) printf '%s' "$model" ;;
    esac
}

normalize_raid_level() {
    local level="${1,,}"

    case "$level" in
        raid0|0)   printf '%s' 'RAID0' ;;
        raid1|1)   printf '%s' 'RAID1' ;;
        raid4|4)   printf '%s' 'RAID4' ;;
        raid5|5)   printf '%s' 'RAID5' ;;
        raid6|6)   printf '%s' 'RAID6' ;;
        raid10|10) printf '%s' 'RAID10' ;;
        raid50|50) printf '%s' 'RAID50' ;;
        raid60|60) printf '%s' 'RAID60' ;;
        linear)    printf '%s' 'Linear' ;;
        *)         printf '%s' "$1" ;;
    esac
}

join_unique_lines() {
    awk 'NF && !seen[$0]++ {
             if (out != "") out = out " + "
             out = out $0
         }
         END { printf "%s", out }'
}

format_raid_size_bytes() {
    local bytes="$1"

    if ! [[ "$bytes" =~ ^[0-9]+$ ]]; then
        printf '%s' "-"
        return
    fi

    awk -v bytes="$bytes" '
        function trim_zero(value) {
            if (value ~ /\.00$/) {
                sub(/\.00$/, "", value)
            } else if (value ~ /\.[0-9]0$/) {
                sub(/0$/, "", value)
            }
            return value
        }
        BEGIN {
            if (bytes >= 1000000000000) {
                value = sprintf("%.2f", bytes / 1000000000000)
                print trim_zero(value) "TB"
            } else if (bytes >= 1000000000) {
                value = sprintf("%.2f", bytes / 1000000000)
                print trim_zero(value) "GB"
            } else if (bytes >= 1000000) {
                value = sprintf("%.2f", bytes / 1000000)
                print trim_zero(value) "MB"
            } else if (bytes >= 1000) {
                value = sprintf("%.2f", bytes / 1000)
                print trim_zero(value) "KB"
            } else {
                print bytes "B"
            }
        }
    '
}

print_raid_detail_table() {
    local row=""
    local -a widths=(0 0 0 0 0)
    local -a columns=()
    local i=0
    local width=0
    local padding=0
    local separator_width=0
    local row_index=0
    local c0 c1 c2 c3 c4

    [ "${#RAID_DETAIL_ROWS[@]}" -gt 0 ] || return

    local -a all_rows=(
        "RAID VOLUME${RAID_DETAIL_SEPARATOR}RAID LEVEL${RAID_DETAIL_SEPARATOR}SIZE${RAID_DETAIL_SEPARATOR}PHYSICAL DRIVES${RAID_DETAIL_SEPARATOR}ARRAY MEMBER"
        "${RAID_DETAIL_ROWS[@]}"
    )

    for row in "${all_rows[@]}"; do
        IFS="$RAID_DETAIL_SEPARATOR" read -r c0 c1 c2 c3 c4 <<< "$row"
        columns=("$c0" "$c1" "$c2" "$c3" "$c4")

        for i in "${!columns[@]}"; do
            width=$(display_width "${columns[$i]}")
            if [ "$width" -gt "${widths[$i]}" ]; then
                widths[$i]=$width
            fi
        done
    done

    echo
    row_index=0

    for row in "${all_rows[@]}"; do
        IFS="$RAID_DETAIL_SEPARATOR" read -r c0 c1 c2 c3 c4 <<< "$row"
        columns=("$c0" "$c1" "$c2" "$c3" "$c4")

        for i in "${!columns[@]}"; do
            if [ "$i" -eq 4 ]; then
                printf '%s\n' "${columns[$i]}"
            else
                width=$(display_width "${columns[$i]}")
                padding=$((widths[$i] - width + 2))
                printf '%s%*s' "${columns[$i]}" "$padding" ""
            fi
        done

        if [ "$row_index" -eq 0 ]; then
            separator_width=0
            for i in "${!widths[@]}"; do
                separator_width=$((separator_width + widths[$i]))
                if [ "$i" -lt 4 ]; then
                    separator_width=$((separator_width + 2))
                fi
            done
            printf '%*s\n' "$separator_width" "" | tr ' ' '-'
        fi

        row_index=$((row_index + 1))
    done
}

# 현재 RAID_DETAIL_ROWS 내용을 컨트롤러 엔트리와 함께 저장합니다.
register_raid_entry() {
    local controller="${1:-}"
    local physical_drives="${2:-}"
    local volumes="${3:-}"
    local source="${4:-unknown}"
    local details=""
    local i=0

    [ -n "$controller" ] || return

    [ -n "$physical_drives" ] || physical_drives="확인 불가"
    [ -n "$volumes" ] || volumes="확인 불가"

    # 같은 탐지 소스에서 동일 컨트롤러가 반복되면 한 번만 저장합니다.
    for i in "${!RAID_ENTRY_CONTROLLERS[@]}"; do
        if [ "${RAID_ENTRY_CONTROLLERS[$i]}" = "$controller" ] &&
           [ "${RAID_ENTRY_SOURCES[$i]}" = "$source" ]; then
            return
        fi
    done

    if [ "${#RAID_DETAIL_ROWS[@]}" -gt 0 ]; then
        details=$(printf '%s\n' "${RAID_DETAIL_ROWS[@]}")
    fi

    RAID_ENTRY_CONTROLLERS+=("$controller")
    RAID_ENTRY_PHYSICAL_DRIVES+=("$physical_drives")
    RAID_ENTRY_VOLUMES+=("$volumes")
    RAID_ENTRY_DETAILS+=("$details")
    RAID_ENTRY_SOURCES+=("$source")
}

find_raid_storcli_command() {
    local candidate=""
    local resolved=""

    if [ -n "${STORCLI_CMD:-}" ] && [ -x "${STORCLI_CMD:-}" ]; then
        printf '%s' "$STORCLI_CMD"
        return
    fi

    for candidate in storcli64 storcli storcli2 perccli64 perccli; do
        resolved=$(command -v "$candidate" 2>/dev/null || true)
        if [ -n "$resolved" ]; then
            printf '%s' "$resolved"
            return
        fi
    done

    for candidate in \
        /opt/MegaRAID/storcli/storcli64 \
        /opt/MegaRAID/storcli/storcli \
        /opt/MegaRAID/storcli2/storcli2 \
        /opt/MegaRAID/perccli/perccli64 \
        /opt/MegaRAID/perccli/perccli \
        /opt/dell/perccli/perccli64 \
        /opt/dell/perccli/perccli \
        /usr/local/sbin/storcli64 \
        /usr/local/sbin/perccli64 \
        /usr/sbin/storcli64 \
        /usr/sbin/perccli64
    do
        if [ -x "$candidate" ]; then
            printf '%s' "$candidate"
            return
        fi
    done
}

# StorCLI/PercCLI에서 특정 Controller 번호에 속한 VD/PD만 골라 상세 행을 만듭니다.
build_storcli_raid_detail_rows() {
    local wanted_controller="$1"
    local volumes=""
    local drives=""
    local ctl dg vd level size display_volume
    local member_count member_lines member_index member_prefix
    local member_id member_model member_type member_size member_text

    volumes=$(
        printf '%s\n' "$RAID_STORCLI_VDS" |
            awk -v wanted="$wanted_controller" '
                /^Controller[[:space:]]*=/ {
                    ctl=$3
                    next
                }
                ctl == wanted &&
                $1 ~ /^[0-9]+\/[0-9]+$/ &&
                toupper($2) ~ /^RAID/ {
                    split($1, a, "/")
                    size="-"
                    for (i=3; i<=NF; i++) {
                        if ($i ~ /^[0-9]+([.][0-9]+)?$/ &&
                            (toupper($(i+1)) == "TB" || toupper($(i+1)) == "GB" ||
                             toupper($(i+1)) == "MB" || toupper($(i+1)) == "KB")) {
                            size=$i toupper($(i+1))
                            break
                        }
                    }
                    printf "%s|%s|%s|%s\n", a[1], a[2], toupper($2), size
                }
            '
    )

    drives=$(
        printf '%s\n' "$RAID_STORCLI_DRIVES" |
            awk -v wanted="$wanted_controller" '
                /^Controller[[:space:]]*=/ {
                    ctl=$3
                    next
                }
                ctl == wanted &&
                $1 ~ /^[0-9]+:[0-9]+$/ &&
                $2 ~ /^[0-9]+$/ {
                    dg=$4
                    if (dg !~ /^[0-9]+$/) next

                    size=$5 toupper($6)
                    intf=$7
                    model=""

                    if (NF >= 12) {
                        last=NF-2
                        for (i=12; i<=last; i++) {
                            if (model != "") model=model " "
                            model=model $i
                        }
                    }

                    gsub(/^[[:space:]]+|[[:space:]]+$/, "", model)
                    printf "%s|%s|%s|%s|%s\n", dg, $1, size, intf, model
                }
            '
    )

    while IFS='|' read -r dg vd level size; do
        [ -n "$dg" ] || continue

        display_volume="VD${vd}"

        member_lines=$(
            printf '%s\n' "$drives" |
                awk -F'|' -v dg="$dg" '$1 == dg { print }'
        )

        member_count=$(
            printf '%s\n' "$member_lines" |
                awk 'NF { count++ } END { print count + 0 }'
        )

        if [ "$member_count" -eq 0 ]; then
            RAID_DETAIL_ROWS+=(
                "${display_volume}${RAID_DETAIL_SEPARATOR}${level}${RAID_DETAIL_SEPARATOR}${size}${RAID_DETAIL_SEPARATOR}0${RAID_DETAIL_SEPARATOR}-"
            )
            continue
        fi

        member_index=0
        while IFS='|' read -r _ member_id member_size member_type member_model; do
            [ -n "$member_id" ] || continue
            member_index=$((member_index + 1))

            if [ "$member_index" -eq "$member_count" ]; then
                member_prefix="└─"
            else
                member_prefix="├─"
            fi

            # EID:Slot은 내부 매칭에만 사용하고 화면에는 노출하지 않습니다.
            member_text="${member_prefix} Disk ${member_index}"
            if [ -n "$member_model" ]; then
                member_text+=" : ${member_model}"
            fi

            [ -n "$member_type" ] && member_text+=" [${member_type}"

            if [ -n "$member_type" ] && [ -n "$member_size" ]; then
                member_text+=" / ${member_size}]"
            elif [ -n "$member_type" ]; then
                member_text+="]"
            elif [ -n "$member_size" ]; then
                member_text+=" [${member_size}]"
            fi

            if [ "$member_index" -eq 1 ]; then
                RAID_DETAIL_ROWS+=(
                    "${display_volume}${RAID_DETAIL_SEPARATOR}${level}${RAID_DETAIL_SEPARATOR}${size}${RAID_DETAIL_SEPARATOR}${member_count}${RAID_DETAIL_SEPARATOR}${member_text}"
                )
            else
                RAID_DETAIL_ROWS+=(
                    "${RAID_DETAIL_SEPARATOR}${RAID_DETAIL_SEPARATOR}${RAID_DETAIL_SEPARATOR}${RAID_DETAIL_SEPARATOR}${member_text}"
                )
            fi
        done <<< "$member_lines"
    done <<< "$volumes"
}

build_mdadm_raid_detail_rows() {
    local md_name=""
    local level=""
    local size_bytes=""
    local size=""
    local member_count=0
    local member_index=0
    local member=""
    local member_name=""
    local member_text=""
    local member_prefix=""
    local member_model=""
    local member_type=""
    local member_size=""
    local member_size_bytes=""
    local member_transport=""
    local -a members=()

    # md/VROC 멤버의 모델명을 가져옵니다.
    # 디스크 정보 수집 단계에서 캐시한 값을 우선 사용하고,
    # 캐시가 없으면 lsblk에서 직접 확인합니다.
    get_mdadm_member_model() {
        local name="$1"
        local value=""

        if declare -p BLOCK_MODEL >/dev/null 2>&1; then
            value=${BLOCK_MODEL[$name]:-}
        fi

        if [ -z "$value" ] && command -v lsblk >/dev/null 2>&1; then
            value=$(
                lsblk -dn -o MODEL "/dev/${name}" 2>/dev/null |
                    head -n 1 |
                    sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
            )
        fi

        printf '%s' "$value"
    }

    # md/VROC 멤버의 실제 인터페이스를 표시용 문자열로 정규화합니다.
    get_mdadm_member_type() {
        local name="$1"
        local transport=""
        local model=""

        case "$name" in
            nvme*)
                printf '%s' "NVMe"
                return
                ;;
        esac

        if declare -p BLOCK_TRAN >/dev/null 2>&1; then
            transport=${BLOCK_TRAN[$name]:-}
        fi

        if [ -z "$transport" ] && command -v lsblk >/dev/null 2>&1; then
            transport=$(
                lsblk -dn -o TRAN "/dev/${name}" 2>/dev/null |
                    head -n 1 |
                    xargs
            )
        fi

        case "${transport,,}" in
            nvme)       printf '%s' "NVMe" ;;
            sata|ata)   printf '%s' "SATA" ;;
            sas)        printf '%s' "SAS" ;;
            usb)        printf '%s' "USB" ;;
            virtio)     printf '%s' "VirtIO" ;;
            scsi)       printf '%s' "SCSI" ;;
            *)
                # transport가 비어 있는 경우 기존 디스크 타입 판별 함수를
                # 사용할 수 있으면 한 번 더 확인합니다.
                if declare -F get_disk_type >/dev/null 2>&1; then
                    model=$(get_mdadm_member_model "$name")
                    get_disk_type "$name" "$model" "" "" ""
                else
                    printf '%s' "-"
                fi
                ;;
        esac
    }

    # md/VROC 멤버의 물리 용량을 SI 단위로 표시합니다.
    get_mdadm_member_size() {
        local name="$1"
        local bytes=""

        if declare -F get_block_size_bytes >/dev/null 2>&1; then
            bytes=$(get_block_size_bytes "$name")
        elif [ -r "/sys/class/block/${name}/size" ]; then
            bytes=$(
                awk '{ printf "%.0f", $1 * 512 }' \
                    "/sys/class/block/${name}/size" 2>/dev/null || true
            )
        elif command -v lsblk >/dev/null 2>&1; then
            bytes=$(
                lsblk -bdn -o SIZE "/dev/${name}" 2>/dev/null |
                    head -n 1 |
                    tr -d '[:space:]'
            )
        fi

        if [[ "$bytes" =~ ^[0-9]+$ ]] && [ "$bytes" -gt 0 ]; then
            format_raid_size_bytes "$bytes"
        else
            printf '%s' "-"
        fi
    }

    for md_name in "${MD_ARRAYS[@]}"; do
        level=""
        size="-"
        members=()

        if [ -r "/sys/block/${md_name}/md/level" ]; then
            level=$(cat "/sys/block/${md_name}/md/level" 2>/dev/null || true)
            level=$(normalize_raid_level "$level")
        fi
        [ -n "$level" ] || level="Configured"

        if [ -r "/sys/block/${md_name}/size" ]; then
            size_bytes=$(awk '{ printf "%.0f", $1 * 512 }' "/sys/block/${md_name}/size" 2>/dev/null || true)
            [ -n "$size_bytes" ] && size=$(format_raid_size_bytes "$size_bytes")
        fi

        for member in /sys/block/"${md_name}"/slaves/*; do
            [ -e "$member" ] || continue
            members+=("${member##*/}")
        done

        member_count=${#members[@]}

        if [ "$member_count" -eq 0 ]; then
            RAID_DETAIL_ROWS+=(
                "/dev/${md_name}${RAID_DETAIL_SEPARATOR}${level}${RAID_DETAIL_SEPARATOR}${size}${RAID_DETAIL_SEPARATOR}0${RAID_DETAIL_SEPARATOR}-"
            )
            continue
        fi

        for member_index in "${!members[@]}"; do
            member_name=${members[$member_index]}

            if [ "$member_index" -eq $((member_count - 1)) ]; then
                member_prefix="└─"
            else
                member_prefix="├─"
            fi

            member_model=$(get_mdadm_member_model "$member_name")
            member_type=$(get_mdadm_member_type "$member_name")
            member_size=$(get_mdadm_member_size "$member_name")

            member_text="${member_prefix}/dev/${member_name}"

            if [ -n "$member_model" ]; then
                member_text+=" : ${member_model}"
            fi

            if [ -n "$member_type" ] && [ "$member_type" != "-" ]; then
                member_text+=" [${member_type}"

                if [ -n "$member_size" ] && [ "$member_size" != "-" ]; then
                    member_text+=" / ${member_size}"
                fi

                member_text+="]"
            elif [ -n "$member_size" ] && [ "$member_size" != "-" ]; then
                member_text+=" [${member_size}]"
            fi

            if [ "$member_index" -eq 0 ]; then
                RAID_DETAIL_ROWS+=(
                    "/dev/${md_name}${RAID_DETAIL_SEPARATOR}${level}${RAID_DETAIL_SEPARATOR}${size}${RAID_DETAIL_SEPARATOR}${member_count}${RAID_DETAIL_SEPARATOR}${member_text}"
                )
            else
                RAID_DETAIL_ROWS+=(
                    "${RAID_DETAIL_SEPARATOR}${RAID_DETAIL_SEPARATOR}${RAID_DETAIL_SEPARATOR}${RAID_DETAIL_SEPARATOR}${member_text}"
                )
            fi
        done
    done
}

# -------------------------
# 1) MegaRAID / StorCLI
# -------------------------
RAID_STORCLI_CMD=$(find_raid_storcli_command)
RAID_STORCLI_OVERVIEW=""
RAID_STORCLI_DRIVES=""
RAID_STORCLI_VDS=""
RAID_STORCLI_SYSTEM_ROWS=""

if [ -n "$RAID_STORCLI_CMD" ]; then
    RAID_STORCLI_OVERVIEW=$(
        "$RAID_STORCLI_CMD" show 2>/dev/null || true
    )

    RAID_STORCLI_DRIVES=$(
        "$RAID_STORCLI_CMD" /call /eall /sall show 2>/dev/null || true
    )

    RAID_STORCLI_VDS=$(
        "$RAID_STORCLI_CMD" /call /vall show 2>/dev/null || true
    )

    RAID_STORCLI_SYSTEM_ROWS=$(
        printf '%s\n' "$RAID_STORCLI_OVERVIEW" |
            awk '
                /^[[:space:]]*System Overview[[:space:]]*:/ {
                    in_overview = 1
                    next
                }

                in_overview && /^[[:space:]]*Ctl[[:space:]]+Model[[:space:]]+/ {
                    header_seen = 1
                    next
                }

                in_overview && header_seen && /^[[:space:]]*-{5,}[[:space:]]*$/ {
                    if (data_seen) exit
                    next
                }

                in_overview && header_seen && /^[[:space:]]*[0-9]+[[:space:]]+/ {
                    if ($1 ~ /^[0-9]+$/ &&
                        $2 !~ /:/ &&
                        $3 ~ /^[0-9]+$/ &&
                        $4 ~ /^[0-9]+$/ &&
                        $5 ~ /^[0-9]+$/ &&
                        $7 ~ /^[0-9]+$/) {
                        print
                        data_seen = 1
                    }
                }
            '
    )

    if [ -n "$RAID_STORCLI_SYSTEM_ROWS" ]; then
        RAID_HAVE_STORCLI=1

        while IFS= read -r storcli_row; do
            [ -n "$storcli_row" ] || continue

            raid_ctl_id=$(printf '%s\n' "$storcli_row" | awk '{ print $1 }')
            raid_model_raw=$(printf '%s\n' "$storcli_row" | awk '{ print $2 }')
            raid_pds=$(printf '%s\n' "$storcli_row" | awk '{ print $4 }')
            raid_vds=$(printf '%s\n' "$storcli_row" | awk '{ print $7 }')

            raid_controller=$(normalize_megaraid_model "$raid_model_raw")

            RAID_DETAIL_ROWS=()
            if [[ "$raid_vds" =~ ^[1-9][0-9]*$ ]]; then
                build_storcli_raid_detail_rows "$raid_ctl_id"
            fi

            register_raid_entry \
                "$raid_controller" \
                "$raid_pds" \
                "$raid_vds" \
                "storcli:${raid_ctl_id}"
        done <<< "$RAID_STORCLI_SYSTEM_ROWS"
    fi
fi

# -----------------------------------------------
# 2) Intel RST/RSTe/VROC / Linux Software RAID
# -----------------------------------------------
MD_ARRAYS=()

for md_path in /sys/block/md*; do
    [ -d "$md_path/md" ] || continue

    md_sectors=$(cat "$md_path/size" 2>/dev/null || true)

    # Intel IMSM/VROC metadata container처럼 0B인 md 장치는 실제 RAID Volume 수에서 제외합니다.
    if ! [[ "$md_sectors" =~ ^[0-9]+$ ]] || [ "$md_sectors" -le 0 ]; then
        continue
    fi

    MD_ARRAYS+=("${md_path##*/}")
done

if [ "${#MD_ARRAYS[@]}" -gt 0 ]; then
    md_platform=""
    md_scan=""

    if command -v mdadm >/dev/null 2>&1; then
        md_platform=$(mdadm --detail-platform 2>/dev/null || true)
        md_scan=$(mdadm --detail --scan 2>/dev/null || true)
    fi

    if printf '%s\n' "$md_platform" | grep -Eqi 'VROC|Virtual RAID on CPU'; then
        raid_controller="Intel VROC"
    elif printf '%s\n%s\n' "$md_platform" "$md_scan" | grep -Eqi 'IMSM|Intel.*Matrix|Intel.*RST'; then
        raid_controller="Intel RST/RSTe"
    else
        raid_controller="Linux Software RAID"
    fi

    RAID_HAVE_MD=1
    raid_volumes=${#MD_ARRAYS[@]}
    md_physical_list=""

    for md_name in "${MD_ARRAYS[@]}"; do
        for slave in /sys/block/"${md_name}"/slaves/*; do
            [ -e "$slave" ] || continue
            md_physical_list+="${slave##*/}"$'\n'
        done
    done

    raid_pds=$(
        printf '%s' "$md_physical_list" |
            awk 'NF && !seen[$0]++ { count++ } END { print count + 0 }'
    )

    RAID_DETAIL_ROWS=()
    build_mdadm_raid_detail_rows

    register_raid_entry \
        "$raid_controller" \
        "$raid_pds" \
        "$raid_volumes" \
        "md"
fi

# -------------------------
# 3) AMD RAIDXpert2
# -------------------------
RCADM_CMD=$(command -v rcadm 2>/dev/null || true)

if [ -n "$RCADM_CMD" ]; then
    RCADM_INFO=$(
        "$RCADM_CMD" -M -qa 2>/dev/null || true
    )

    if [ -n "$RCADM_INFO" ]; then
        RAID_HAVE_RCADM=1

        raid_array_count=$(
            printf '%s\n' "$RCADM_INFO" |
                awk 'tolower($0) ~ /^[[:space:]]*array[[:space:]]+[0-9]+/ { count++ }
                     END { print count + 0 }'
        )

        RAID_DETAIL_ROWS=()
        register_raid_entry \
            "AMD RAIDXpert2" \
            "확인 불가" \
            "$raid_array_count" \
            "rcadm"
    fi
fi

# ------------------------------------
# 4) LSI SAS3 / ASUS PIKE (SAS3IRCU)
# ------------------------------------
SAS3IRCU_CMD=$(command -v sas3ircu 2>/dev/null || true)

if [ -n "$SAS3IRCU_CMD" ]; then
    SAS3_LIST=$(
        "$SAS3IRCU_CMD" list 2>/dev/null || true
    )

    if printf '%s\n' "$SAS3_LIST" | grep -Eqi 'SAS3|SAS3008|PIKE|Controller'; then
        raid_model=$(
            printf '%s\n' "$SAS3_LIST" |
                awk '
                    /SAS[0-9]+|PIKE|Pike/ {
                        line=$0
                        sub(/^[[:space:]]+/, "", line)
                        print line
                        exit
                    }
                '
        )

        RAID_HAVE_SAS3=1
        RAID_DETAIL_ROWS=()

        register_raid_entry \
            "${raid_model:-LSI SAS3 / ASUS PIKE}" \
            "확인 불가" \
            "확인 불가" \
            "sas3ircu"
    fi
fi

# -------------------------------------------------
# 5) 관리 도구에서 확인하지 못한 PCI RAID/SAS 컨트롤러
# -------------------------------------------------
if command -v lspci >/dev/null 2>&1; then
    while IFS= read -r RAID_PCI_LINE; do
        [ -n "$RAID_PCI_LINE" ] || continue

        raid_controller=$(
            printf '%s\n' "$RAID_PCI_LINE" |
                sed -E 's/^[^[:space:]]+[[:space:]]+[^:]+:[[:space:]]*//'
        )
        [ -n "$raid_controller" ] || continue

        raid_controller_lower=${raid_controller,,}

        # 이미 관리 유틸리티로 같은 계열을 확인했다면 PCI fallback은 중복 출력하지 않습니다.
        if [ "$RAID_HAVE_STORCLI" -eq 1 ] &&
           [[ "$raid_controller_lower" == *megaraid* ||
              "$raid_controller_lower" == *broadcom* ||
              "$raid_controller_lower" == *lsi* ||
              "$raid_controller_lower" == *avago* ||
              "$raid_controller_lower" == *perc* ||
              "$raid_controller_lower" == *pike* ]]; then
            continue
        fi

        if [ "$RAID_HAVE_MD" -eq 1 ] &&
           [[ "$raid_controller_lower" == *intel* ||
              "$raid_controller_lower" == *vroc* ||
              "$raid_controller_lower" == *rst* ]]; then
            continue
        fi

        if [ "$RAID_HAVE_RCADM" -eq 1 ] &&
           [[ "$raid_controller_lower" == *amd* ]]; then
            continue
        fi

        if [ "$RAID_HAVE_SAS3" -eq 1 ] &&
           [[ "$raid_controller_lower" == *sas3* ||
              "$raid_controller_lower" == *sas3008* ||
              "$raid_controller_lower" == *pike* ]]; then
            continue
        fi

        RAID_DETAIL_ROWS=()
        register_raid_entry \
            "$raid_controller" \
            "확인 불가" \
            "확인 불가" \
            "pci"
    done < <(
        LC_ALL=C lspci 2>/dev/null |
            grep -Ei 'RAID bus controller|SAS controller|Serial Attached SCSI controller' || true
    )
fi

# RAID 요약 출력
# RAID Management / RAID Configuration / Controller Status는 화면에 출력하지 않습니다.
# 컨트롤러가 여러 종류/여러 장 존재하면 각 컨트롤러별로 요약과 상세 표를 연속 출력합니다.
if [ "${#RAID_ENTRY_CONTROLLERS[@]}" -eq 0 ]; then
    print_item "RAID Controller" "Not Detected"
else
    for raid_entry_index in "${!RAID_ENTRY_CONTROLLERS[@]}"; do
        if [ "$raid_entry_index" -gt 0 ]; then
            echo
        fi

        print_item "RAID Controller" "${RAID_ENTRY_CONTROLLERS[$raid_entry_index]}"
        print_item "Physical Drives" "${RAID_ENTRY_PHYSICAL_DRIVES[$raid_entry_index]}"
        print_item "RAID Volumes" "${RAID_ENTRY_VOLUMES[$raid_entry_index]}"

        RAID_DETAIL_ROWS=()
        raid_entry_details=${RAID_ENTRY_DETAILS[$raid_entry_index]}
        raid_detail_row=""

        if [ -n "$raid_entry_details" ]; then
            while IFS= read -r raid_detail_row || [ -n "$raid_detail_row" ]; do
                [ -n "$raid_detail_row" ] && RAID_DETAIL_ROWS+=("$raid_detail_row")
            done <<< "$raid_entry_details"

            print_raid_detail_table
        fi
    done
fi

#
# 랜카드 정보
#

print_section "랜카드 정보"

NETWORK_FOUND=0

for net_path in /sys/class/net/*; do
    [ -e "$net_path" ] || continue
    [ -e "$net_path/device" ] || continue

    interface=${net_path##*/}
    [ "$interface" = "lo" ] && continue

    mac_address=$(cat "$net_path/address" 2>/dev/null || true)
    link_state=$(cat "$net_path/operstate" 2>/dev/null || true)
    device_path=$(readlink -f "$net_path/device" 2>/dev/null || true)
    device_name=${device_path##*/}
    nic_model=""

    # PCI/PCIe 랜카드는 lspci에서 모델명을 가져옵니다.
    if [[ "$device_name" =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[[:xdigit:]]{2}\.[0-7]$ ]] &&
       command -v lspci >/dev/null 2>&1; then

        nic_model=$(
            LC_ALL=C lspci -s "$device_name" 2>/dev/null |
                sed -E \
                    's/^[^[:space:]]+[[:space:]]+[^:]+:[[:space:]]*//'
        )
    fi

    # USB/가상 랜카드 등은 udev 정보에서 모델명을 확인합니다.
    if [ -z "$nic_model" ] &&
       command -v udevadm >/dev/null 2>&1; then

        udev_info=$(
            udevadm info \
                --query=property \
                --path="$net_path" \
                2>/dev/null || true
        )

        nic_vendor=$(
            printf '%s\n' "$udev_info" |
                awk -F= '
                    $1 == "ID_VENDOR_FROM_DATABASE" ||
                    $1 == "ID_VENDOR" {
                        print $2
                        exit
                    }
                '
        )

        nic_model=$(
            printf '%s\n' "$udev_info" |
                awk -F= '
                    $1 == "ID_MODEL_FROM_DATABASE" ||
                    $1 == "ID_MODEL" {
                        print $2
                        exit
                    }
                '
        )

        nic_vendor=${nic_vendor//_/ }
        nic_model=${nic_model//_/ }

        if [ -n "$nic_vendor" ] && [ -n "$nic_model" ]; then
            nic_model="$nic_vendor $nic_model"
        elif [ -n "$nic_vendor" ]; then
            nic_model="$nic_vendor"
        fi
    fi

    [ -n "$mac_address" ] || mac_address="-"
    [ -n "$link_state" ] || link_state="unknown"
    [ -n "$nic_model" ] || nic_model="모델 확인 불가"

    if [ "$NETWORK_FOUND" -eq 0 ]; then
        printf '%-20s %-18s %-12s %s\n' \
            "Interface" "MAC Address" "Status" "Model"
        printf '%-20s %-18s %-12s %s\n' \
            "--------------------" \
            "------------------" \
            "------------" \
            "------------------------------------------"
    fi

    printf '%-20s %-18s %-12s %s\n' \
        "$interface" "$mac_address" "$link_state" "$nic_model"

    NETWORK_FOUND=1
done

if [ "$NETWORK_FOUND" -eq 0 ]; then
    echo "장착된 랜카드가 없습니다."
fi

#
# 장착된 GPU 정보
#

print_section "GPU 정보"

if command -v lspci >/dev/null 2>&1; then
    GPU_INFO=$(
        LC_ALL=C lspci 2>/dev/null |
            grep -Ei \
                'VGA compatible controller|3D controller|Display controller' \
                || true
    )

    if [ -n "$GPU_INFO" ]; then
        printf '%s\n' "$GPU_INFO"
    else
        echo "장착된 GPU가 없습니다."
    fi
else
    echo "lspci: 미설치 또는 실행 불가 (pciutils 패키지 필요)"
fi

#
# NVIDIA 드라이버 및 GPU 상태
#

print_section "GPU 드라이버"

if command -v nvidia-smi >/dev/null 2>&1; then
    nvidia-smi
else
    echo "nvidia-smi: 미설치 또는 실행 불가"
fi

#
# CUDA Toolkit 설치 상태
#

print_section "CUDA Toolkit 설치 상태"

NVCC_BIN=$(find_nvcc_binary || true)
SUDO_USER_NVCC=""
SUDO_USER_NVCC_VERSION=""
NVCC_VERSION_OUTPUT=""

if [ -n "$NVCC_BIN" ]; then
    print_item "Installed" "yes"
    echo
    if NVCC_VERSION_OUTPUT=$(run_nvcc_version "$NVCC_BIN" 2>&1); then
        printf '%s\n' "$NVCC_VERSION_OUTPUT"
    else
        print_item "Version" "확인 불가"
    fi
elif SUDO_USER_NVCC=$(find_sudo_user_nvcc); then
    print_item "Installed" "yes"
    echo
    if SUDO_USER_NVCC_VERSION=$(
        run_sudo_user_nvcc_version "$SUDO_USER_NVCC" 2>&1
    ); then
        printf '%s\n' "$SUDO_USER_NVCC_VERSION"
    else
        print_item "Version" "확인 불가"
    fi
else
    print_item "Installed" "no"
fi

#
# cuDNN 설치 상태
#

print_section "cuDNN 설치 상태"

check_cudnn

print_footer

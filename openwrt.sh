#!/bin/sh

# ====== 可配置区域 ======
REMOTE_SCRIPT_URL="https://sh.feiyangs.cn/openwrt.sh"
REMOTE_SCRIPT_FALLBACK_URL="https://raw.githubusercontent.com/feiyang1128/sh-manage/main/openwrt.sh"
LOCAL_SCRIPT_PATH="/root/opt.sh"
GITHUB_PROXY="https://gh-proxy.org/"
TMP_DIR="/tmp/install_tmp"
ISTORE_URL="https://istore.linkease.com/repo/all/store/"

# ====== 颜色定义 ======
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
NC='\033[0m'

PKG_MANAGER="${PKG_MANAGER:-}"

info() {
    printf "%b\n" "${YELLOW}$*${NC}"
}

success() {
    printf "%b\n" "${GREEN}$*${NC}"
}

error() {
    printf "%b\n" "${RED}$*${NC}" >&2
}

detect_pkg_manager() {
    if [ -n "$PKG_MANAGER" ]; then
        case "$PKG_MANAGER" in
            opkg|apk)
                if command -v "$PKG_MANAGER" >/dev/null 2>&1; then
                    return 0
                fi
                error "指定的包管理器不可用：$PKG_MANAGER"
                return 1
                ;;
            *)
                error "不支持的包管理器：$PKG_MANAGER，仅支持 opkg 或 apk。"
                return 1
                ;;
        esac
    fi

    if command -v opkg >/dev/null 2>&1; then
        PKG_MANAGER="opkg"
    elif command -v apk >/dev/null 2>&1; then
        PKG_MANAGER="apk"
    else
        error "未找到 apk 或 opkg，无法管理软件包。"
        return 1
    fi
}

pkg_update() {
    detect_pkg_manager || return 1

    case "$PKG_MANAGER" in
        apk) apk update ;;
        opkg) opkg update ;;
    esac
}

pkg_install() {
    detect_pkg_manager || return 1

    case "$PKG_MANAGER" in
        apk) apk add "$@" ;;
        opkg) opkg install "$@" ;;
    esac
}

pkg_install_file() {
    file_path="$1"
    detect_pkg_manager || return 1

    case "$PKG_MANAGER" in
        apk)
            case "$file_path" in
                *.apk) ;;
                *)
                    error "当前系统使用 apk，不能直接安装非 .apk 包：$file_path"
                    return 1
                    ;;
            esac
            apk add --allow-untrusted "$file_path"
            ;;
        opkg)
            case "$file_path" in
                *.ipk) ;;
                *)
                    error "当前系统使用 opkg，不能直接安装非 .ipk 包：$file_path"
                    return 1
                    ;;
            esac
            opkg install "$file_path" || opkg install --force-depends "$file_path"
            ;;
    esac
}

pkg_remove() {
    detect_pkg_manager || return 1

    case "$PKG_MANAGER" in
        apk) apk del "$@" ;;
        opkg) opkg remove "$@" ;;
    esac
}

pkg_is_installed() {
    package_name="$1"
    detect_pkg_manager || return 1

    case "$PKG_MANAGER" in
        apk) apk info -e "$package_name" >/dev/null 2>&1 ;;
        opkg) opkg status "$package_name" >/dev/null 2>&1 ;;
    esac
}

pkg_remove_if_installed() {
    package_name="$1"

    if pkg_is_installed "$package_name"; then
        pkg_remove "$package_name"
    else
        info "软件包未安装，跳过卸载：$package_name"
    fi
}

curl_usable() {
    command -v curl >/dev/null 2>&1 && curl --version >/dev/null 2>&1
}

download_file() {
    url="$1"
    output="$2"

    if command -v wget >/dev/null 2>&1; then
        if wget -qO "$output" "$url"; then
            return 0
        fi
        info "wget 下载失败，尝试使用 curl..."
    fi

    if curl_usable; then
        if curl -fsL -o "$output" "$url"; then
            return 0
        fi
        info "curl 下载失败。"
    elif command -v curl >/dev/null 2>&1; then
        info "curl 命令不可用或依赖缺失，跳过 curl。"
    fi

    error "未找到可用的 wget 或 curl，无法下载文件。"
    return 1
}

download_text() {
    url="$1"

    if command -v wget >/dev/null 2>&1; then
        if wget -qO- "$url"; then
            return 0
        fi
    fi

    if curl_usable; then
        if curl -fsL --connect-timeout 15 "$url"; then
            return 0
        fi
    elif command -v curl >/dev/null 2>&1; then
        info "curl 命令不可用或依赖缺失，跳过 curl。" >&2
    fi

    error "未找到可用的 wget 或 curl，无法请求网络。"
    return 1
}

proxy_url() {
    url="$1"

    if [ -n "$GITHUB_PROXY" ]; then
        printf "%s%s\n" "$GITHUB_PROXY" "$url"
    else
        printf "%s\n" "$url"
    fi
}

get_github_api() {
    api_url="$1"
    response=""

    if [ -n "$GITHUB_PROXY" ]; then
        proxy_api_url=$(proxy_url "$api_url")
        response=$(download_text "$proxy_api_url" 2>/dev/null || true)
    fi

    if [ -z "$response" ] || [ "$response" = "null" ]; then
        response=$(download_text "$api_url" 2>/dev/null || true)
    fi

    if [ -z "$response" ]; then
        error "API 返回空响应！"
        return 1
    fi

    if echo "$response" | jq -e 'type == "object" and has("message")' >/dev/null 2>&1; then
        error_msg=$(echo "$response" | jq -r '.message')
        error "GitHub API 错误: $error_msg"
        return 1
    fi

    printf "%s\n" "$response"
}

read_input() {
    prompt="$1"
    var_name="$2"
    printf "%s" "$prompt"
    IFS= read -r "$var_name"
}

ensure_interactive_input() {
    if [ ! -t 0 ] && [ -r /dev/tty ]; then
        exec </dev/tty
    fi

    if [ ! -t 0 ]; then
        error "当前不是交互式终端，无法显示菜单。请执行：sh $LOCAL_SCRIPT_PATH"
        exit 1
    fi
}

read_menu_choice() {
    printf "%s" "请输入选项 [0-13]: "

    while true; do
        if ! IFS= read -r choice; then
            error "未读取到输入，退出脚本。"
            exit 1
        fi

        case "$choice" in
            "") ;;
            *) return 0 ;;
        esac
    done
}

create_tmp_dir() {
    mkdir -p "$TMP_DIR"
    info "使用临时文件夹：$TMP_DIR"
}

cleanup_tmp_dir() {
    if [ -d "$TMP_DIR" ]; then
        info "清理临时文件夹：$TMP_DIR"
        rm -rf "$TMP_DIR"
    fi
}

trap 'cleanup_tmp_dir' EXIT
trap 'exit 1' INT TERM

get_script() {
    info "安装/更新脚本中..."
    download_file "$REMOTE_SCRIPT_URL" "$LOCAL_SCRIPT_PATH" || download_file "$REMOTE_SCRIPT_FALLBACK_URL" "$LOCAL_SCRIPT_PATH" || {
        error "脚本安装/更新失败！"
        exit 1
    }
    chmod +x "$LOCAL_SCRIPT_PATH" 2>/dev/null || true
    success "脚本安装/更新成功！"
    if [ -r /dev/tty ]; then
        sh "$LOCAL_SCRIPT_PATH" </dev/tty
    else
        sh "$LOCAL_SCRIPT_PATH"
    fi
    exit $?
}

delete_script() {
    info "确定要删除脚本文件吗？(y/n)"
    read_input "请输入 (y/n): " confirmation

    case "$confirmation" in
        y|Y)
            info "正在删除脚本文件..."
            if [ -f "$LOCAL_SCRIPT_PATH" ]; then
                rm -f "$LOCAL_SCRIPT_PATH" && success "脚本文件已删除。" && exit 0
                error "脚本删除失败！"
            else
                error "脚本文件不存在，无法删除！"
            fi
            ;;
        *)
            success "取消删除操作。"
            ;;
    esac
}

get_architecture() {
    arch=$(uname -m)
    if [ "$arch" = "aarch64" ]; then
        echo "arm64"
    elif [ "$arch" = "x86_64" ]; then
        echo "amd64"
    else
        echo "未知架构：$arch"
    fi
}

ensure_jq() {
    if command -v jq >/dev/null 2>&1; then
        return 0
    fi

    info "未检测到 jq，正在安装 jq..." >&2
    pkg_update >/dev/null 2>&1
    pkg_install jq || {
        error "jq 安装失败！"
        return 1
    }
    success "jq 安装成功！" >&2
}

get_latest_version() {
    repo="$1"
    add_v="$2"

    ensure_jq || return 1

    api_url="https://api.github.com/repos/$repo/releases/latest"

    info "正在获取 GitHub 项目 '$repo' 的最新版本号..." >&2

    response=$(get_github_api "$api_url") || return 1

    latest_version=$(echo "$response" | jq -r '.tag_name // "null"')

    if [ "$latest_version" = "null" ] || [ -z "$latest_version" ]; then
        error "获取最新版本失败！未找到有效的版本号。"
        info "API 响应前 20 行：" >&2
        echo "$response" | head -20 >&2
        return 1
    fi

    case "$add_v:$latest_version" in
        true:v*) ;;
        true:*) latest_version="v$latest_version" ;;
        false:v*) latest_version=${latest_version#v} ;;
    esac

    success "最新版本号：$latest_version" >&2
    echo "$latest_version"
}

get_release_asset_url() {
    repo="$1"
    name_glob="$2"

    ensure_jq || return 1

    api_url="https://api.github.com/repos/$repo/releases/latest"
    response=$(get_github_api "$api_url") || return 1

    echo "$response" | jq -r '.assets[] | "\(.name) \(.browser_download_url)"' | while IFS= read -r asset; do
        asset_name=${asset%% *}
        asset_url=${asset#* }

        case "$asset_name" in
            $name_glob)
                echo "$asset_url"
                break
                ;;
        esac
    done
}

update_feeds() {
    info "正在更新软件源..."
    pkg_update && success "软件源更新完成。" || error "更新失败！"
}

install_openclash() {
    detect_pkg_manager || return 1
    create_tmp_dir
    info "正在获取 OpenClash 最新版本号..."

    retry_count=0
    max_retries=5
    latest_version=""

    while [ "$retry_count" -lt "$max_retries" ] && [ -z "$latest_version" ]; do
        latest_version=$(get_latest_version "vernesong/OpenClash" "false")
        if [ -z "$latest_version" ]; then
            retry_count=$((retry_count + 1))
            info "获取版本失败，第 $retry_count 次重试..."
            sleep 2
        fi
    done

    if [ -z "$latest_version" ]; then
        error "无法获取 OpenClash 版本号，使用默认版本 v0.47.028"
        latest_version="0.47.028"
    fi

    success "准备安装 OpenClash，版本：v$latest_version"

    case "$PKG_MANAGER" in
        apk)
            package_pattern="luci-app-openclash_*_all.apk"
            package_file="$TMP_DIR/luci-app-openclash.apk"
            ;;
        *)
            package_pattern="luci-app-openclash_*_all.ipk"
            package_file="$TMP_DIR/luci-app-openclash.ipk"
            ;;
    esac

    package_url=$(get_release_asset_url "vernesong/OpenClash" "$package_pattern")
    if [ -z "$package_url" ] && [ "$PKG_MANAGER" = "opkg" ]; then
        package_url="https://github.com/vernesong/OpenClash/releases/download/v${latest_version}/luci-app-openclash_${latest_version}_all.ipk"
    fi

    if [ -z "$package_url" ]; then
        error "未找到适合 $PKG_MANAGER 的 OpenClash 安装包。"
        info "如果上游仅发布 .ipk，apk 系统需要等待 .apk 包或手动转换/编译。"
        return 1
    fi

    wget_url=$(proxy_url "$package_url")

    info "开始下载 OpenClash..."
    info "下载链接：$wget_url"

    if ! download_file "$wget_url" "$package_file"; then
        error "代理下载失败，尝试直接下载..."
        download_file "$package_url" "$package_file" || {
            error "所有下载方式都失败！"
            info "请手动下载并安装：$package_url"
            return 1
        }
    fi

    info "安装 OpenClash..."
    pkg_install_file "$package_file" || {
        error "OpenClash 安装失败！"
        return 1
    }
    success "OpenClash 安装完成。"

    architecture=$(get_architecture)
    info "当前系统架构：$architecture"
    info "正在下载 OpenClash 内核文件..."

    raw_kernel_url="https://raw.githubusercontent.com/vernesong/OpenClash/core/master/meta/clash-linux-${architecture}.tar.gz"
    kernel_url=$(proxy_url "$raw_kernel_url")
    info "内核下载链接：$kernel_url"

    mkdir -p /etc/openclash/core/

    if download_file "$kernel_url" "$TMP_DIR/clash-linux-$architecture.tar.gz"; then
        success "内核下载成功，正在解压..."
        tar -xzvf "$TMP_DIR/clash-linux-$architecture.tar.gz" -C /etc/openclash/core/
        clash_bin=$(find /etc/openclash/core/ -name "clash" -type f 2>/dev/null | head -n1)
        if [ -n "$clash_bin" ]; then
            mv "$clash_bin" /etc/openclash/core/clash_meta
            chmod +x /etc/openclash/core/clash_meta
            success "OpenClash 内核安装完成。"
        else
            info "未找到 clash 可执行文件，可能需要手动检查。"
        fi
    else
        info "内核下载失败，您可能需要手动安装内核。"
        info "手动下载链接：$raw_kernel_url"
    fi
}

uninstall_openclash() {
    detect_pkg_manager || return 1
    info "正在卸载 OpenClash..."
    pkg_remove luci-app-openclash || {
        error "OpenClash 卸载失败！"
        return 1
    }
    rm -rf "/etc/openclash/" || {
        error "OpenClash 配置目录删除失败！"
        return 1
    }
    success "OpenClash 卸载完成。"
}

install_beforeopenclash() {
    detect_pkg_manager || return 1
    info "正在安装 OpenClash 必备组件..."
    pkg_install bash iptables dnsmasq-full curl ca-bundle ipset ip-full iptables-mod-tproxy iptables-mod-extra ruby ruby-yaml kmod-tun kmod-inet-diag unzip luci-compat luci luci-base jq || {
        error "OpenClash 必备组件安装失败！"
        return 1
    }
    success "OpenClash 必备组件安装完成。"
}

uninstall_beforeopenclash() {
    info "为避免误删 LuCI、dnsmasq、curl 等系统关键组件，此菜单不会自动卸载 OpenClash 依赖。"
    info "如确需卸载，请在确认影响后手动执行对应的 apk del 或 opkg remove。"
}

install_istore() {
    detect_pkg_manager || return 1
    create_tmp_dir
    info "正在获取 iStore 最新版本信息..."

    if [ "$PKG_MANAGER" = "apk" ]; then
        error "iStore 当前源提供的是 .ipk 包，apk 系统不能直接安装。"
        info "请等待 iStore 提供 .apk 源，或在 opkg 固件上使用该功能。"
        return 1
    fi

    files=$(download_text "$ISTORE_URL" | grep -o 'href="[^"]*\.ipk"' | cut -d '"' -f2)
    taskd=$(echo "$files" | grep 'taskd' | sort -V | tail -n1)
    xterm=$(echo "$files" | grep 'luci-lib-xterm' | sort -V | tail -n1)
    libtaskd=$(echo "$files" | grep 'luci-lib-taskd' | sort -V | tail -n1)
    appstore=$(echo "$files" | grep 'luci-app-store' | sort -V | tail -n1)

    if [ -z "$taskd" ] || [ -z "$xterm" ] || [ -z "$libtaskd" ] || [ -z "$appstore" ]; then
        error "未能解析 iStore 所需组件，请检查网络或 iStore 源。"
        return 1
    fi

    info "下载并安装 iStore 所需的 4 个组件..."

    for pkg in $taskd $xterm $libtaskd $appstore; do
        url="${ISTORE_URL}${pkg}"
        filename="$TMP_DIR/$(basename "$pkg")"
        info "下载：$url"

        download_file "$url" "$filename" || {
            error "下载 $pkg 失败！"
            return 1
        }

        info "安装 $pkg..."
        pkg_install_file "$filename" || {
            error "安装 $pkg 失败！"
            return 1
        }
    done

    success "iStore 安装完成。"
}

uninstall_istore() {
    detect_pkg_manager || return 1
    info "正在卸载 iStore..."
    pkg_remove luci-app-store luci-lib-taskd luci-lib-xterm taskd || {
        error "iStore 卸载失败！"
        return 1
    }
    success "iStore 卸载完成。"
}

install_sftp() {
    detect_pkg_manager || return 1
    info "正在安装 SFTP 服务..."
    pkg_install vsftpd openssh-sftp-server || {
        error "SFTP 服务安装失败！"
        return 1
    }
    success "SFTP 服务安装完成。"
}

uninstall_sftp() {
    detect_pkg_manager || return 1
    info "正在卸载 SFTP 服务..."
    pkg_remove vsftpd openssh-sftp-server || {
        error "SFTP 服务卸载失败！"
        return 1
    }
    success "SFTP 服务卸载完成。"
}

install_docker() {
    detect_pkg_manager || return 1
    info "正在安装 Docker..."

    case "$PKG_MANAGER" in
        apk)
            docker_packages="docker dockerd luci-app-dockerman luci-i18n-dockerman-zh-cn"
            ;;
        opkg)
            docker_packages="docker dockerd luci-app-dockerman luci-i18n-dockerman-zh-cn"
            ;;
    esac

    pkg_install $docker_packages || {
        error "Docker 安装失败！"
        info "如果当前软件源没有 LuCI Dockerman 相关包，可先更新软件源或手动安装对应源。"
        return 1
    }

    config_file="/etc/sysctl.d/12-br-netfilter-ip.conf"
    if [ -f "$config_file" ]; then
        info "注释掉 bridge-nf-call 配置..."
        sed -i 's/^net.bridge.bridge-nf-call-ip6tables=1/# net.bridge.bridge-nf-call-ip6tables=1/g' "$config_file"
        sed -i 's/^net.bridge.bridge-nf-call-iptables=1/# net.bridge.bridge-nf-call-iptables=1/g' "$config_file"
        sysctl -p "$config_file" 2>/dev/null || true
        success "已成功注释 bridge-nf-call 配置。"
    else
        info "配置文件 $config_file 不存在，跳过注释步骤。"
    fi

    if [ -x /etc/init.d/dockerd ]; then
        info "正在启用并启动 Docker 服务..."
        /etc/init.d/dockerd enable || {
            error "Docker 开机启动设置失败！"
            return 1
        }
        /etc/init.d/dockerd start || {
            error "Docker 服务启动失败！"
            return 1
        }
    else
        error "未找到 /etc/init.d/dockerd，Docker 服务可能未正确安装。"
        return 1
    fi

    if command -v docker >/dev/null 2>&1; then
        if docker info >/dev/null 2>&1; then
            success "Docker 安装并启动成功！"
        else
            info "Docker 命令已安装，但 daemon 暂未返回正常状态，请稍后执行 docker info 检查。"
        fi
    else
        info "未找到 docker 命令，当前源可能只安装了 dockerd。"
    fi
}

uninstall_docker() {
    detect_pkg_manager || return 1
    info "正在卸载 Docker..."

    if [ -x /etc/init.d/dockerd ]; then
        info "正在停止并禁用 Docker 服务..."
        /etc/init.d/dockerd stop 2>/dev/null || true
        /etc/init.d/dockerd disable 2>/dev/null || true
    fi

    for package_name in docker dockerd luci-app-dockerman luci-i18n-dockerman-zh-cn; do
        pkg_remove_if_installed "$package_name" || {
            error "Docker 相关软件包卸载失败：$package_name"
            return 1
        }
    done

    success "Docker 卸载完成。"
    info "镜像、容器和卷数据不会自动删除；如需清理，请手动检查 /opt/docker 或 /var/lib/docker。"
}

show_menu() {
    ensure_interactive_input

    while true; do
        detect_pkg_manager || exit 1
        printf "%b\n" "${YELLOW}=================================================${NC}"
        printf "%b\n" "${GREEN}==========欢迎使用 Feiyang OpenWrt 管理脚本=========${NC}"
        printf "%b\n" "${YELLOW}========    脚本管理  sh /root/opt.sh   ==========${NC}"
        printf "%b\n" "${YELLOW}========    当前包管理器：${PKG_MANAGER:-unknown}                  ==========${NC}"
        printf "%b\n" "${YELLOW}=================================================${NC}"
        printf "%s\n" "1. 更新软件源"
        printf "%s\n" "2. 安装 OpenClash"
        printf "%s\n" "3. 安装 iStore"
        printf "%s\n" "4. 卸载 OpenClash"
        printf "%s\n" "5. 卸载 iStore"
        printf "%s\n" "6. 安装 SFTP 服务"
        printf "%s\n" "7. 卸载 SFTP 服务"
        printf "%s\n" "8. 安装 OpenClash 必备组件"
        printf "%s\n" "9. 卸载 OpenClash 必备组件（安全提示）"
        printf "%s\n" "10. 安装 Docker"
        printf "%s\n" "11. 卸载 Docker"
        printf "%s\n" "12. 更新脚本"
        printf "%s\n" "13. 删除脚本"
        printf "%s\n" "0. 退出"
        printf "%b\n" "${YELLOW}=================================================${NC}"

        read_menu_choice

        case "$choice" in
            1) update_feeds ;;
            2) install_openclash ;;
            3) install_istore ;;
            4) uninstall_openclash ;;
            5) uninstall_istore ;;
            6) install_sftp ;;
            7) uninstall_sftp ;;
            8) install_beforeopenclash ;;
            9) uninstall_beforeopenclash ;;
            10) install_docker ;;
            11) uninstall_docker ;;
            12) get_script ;;
            13) delete_script ;;
            0) success "退出脚本"; exit 0 ;;
            *) error "无效选项，请重新输入。" ;;
        esac

        if ! read_input "任务已完成，是否继续操作？(任意键继续，N/n 退出脚本): " exit_choice; then
            error "未读取到输入，退出脚本。"
            exit 1
        fi
        case "$exit_choice" in
            N|n)
                success "退出脚本"
                exit 0
                ;;
        esac
    done
}

if [ ! -f "$LOCAL_SCRIPT_PATH" ]; then
    get_script
fi

show_menu

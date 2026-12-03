#!/bin/bash
set -Eeuo pipefail

# 清理临时文件 trap
cleanup_temp() {
    if [[ -n "${temp_dir:-}" ]] && [[ -d "$temp_dir" ]]; then
        if [[ "${preserve_domain_backup:-0}" -eq 1 ]]; then
            printf '\n[WARN] 网站备份尚未恢复，保留临时目录: %s\n' "$temp_dir" >&2
        else
            rm -rf "$temp_dir"
        fi
    fi
    # 清理根目录可能的残留临时文件
    rm -f /temp.c /temp.cpp 2>/dev/null || true
}
# 用户中断信号处理
handle_interrupt()
{
    echo
    red "操作已取消"
    echo
    cleanup_temp
    exit 130
}
trap cleanup_temp EXIT INT TERM
trap handle_interrupt INT TERM
# 任何未预期失败都打印出错位置，便于定位静默退出
trap 'rc=$?; if [ "${BASH_SUBSHELL:-0}" -eq 0 ]; then printf "\n[ERROR] 脚本未预期失败\n  行号: %s\n  函数: %s\n  状态: %s\n" "$LINENO" "${FUNCNAME[0]:-main}" "$rc" >&2; fi' ERR



#系统信息
# 指令集
unset machine
# 系统
unset release
# 系统版本
unset systemVersion
unset apt
unset apt_no_install_recommends
unset dnf
unset dnf_no_install_recommends
# CPU线程数
unset cpu_thread_num
# 系统时区
unset timezone
# ssh service name
unset ssh_service

#安装配置信息
nginx_version="nginx-1.31.10"
openssl_version="openssl-3.6.5"
nginx_prefix="/usr/local/nginx"
nginx_config="${nginx_prefix}/conf/nginx.conf"
nginx_service="/etc/systemd/system/nginx.service"
nginx_is_installed=""

php_version="php-8.4.26"
php_prefix="/usr/local/php"
php_service="/etc/systemd/system/php-fpm.service"
unset php_is_installed

cloudreve_version="3.8.3"
cloudreve_prefix="/usr/local/cloudreve"
cloudreve_service="/etc/systemd/system/cloudreve.service"

# 1. 新增Reality相关变量和函数
reality_private_key=""
reality_password=""
reality_short_ids=""
reality_server_names=""
reality_dest=""
reality_hash32=""

# VLESS Encryption (enc) 密钥对变量
xhttp_encryption=""
xhttp_decryption=""
xhttp_cdn_domain=""


# XHTTP 高级参数（服务端默认值，可根据需要调整）
xhttp_server_mode="auto"                  # packet-up / stream-up / stream-one / auto
xhttp_client_mode="packet-up"             # packet-up (CDN穿透最佳) / stream-up / stream-one / auto
xhttp_padding="100-1000"                   # header padding 随机字节范围
xhttp_padding_key="x_padding"
xhttp_padding_header="X-Padding"
xhttp_padding_placement="queryInHeader"
xhttp_padding_method="repeat-x"
xhttp_grpc_header=false                    # false=启用 gRPC 伪装，true=关闭
xhttp_sse_header=false                     # false=启用 SSE 伪装，true=关闭
xhttp_streamup_keepalive="20-80"           # stream-up 模式保活间隔秒（随机范围）

# XHTTP XMUX 配置（服务端默认值）
xhttp_xmux_max_concurrency="0"
xhttp_xmux_max_connections="3"
xhttp_xmux_c_reuse_times="0"
xhttp_xmux_request_times="600-900"
xhttp_xmux_reusable_secs="1800-3000"
xhttp_xmux_h_keepalive="0"

# XHTTP 分包上行配置
xhttp_sc_max_each_post="1000000"
xhttp_sc_min_posts_interval="30"


unset cloudreve_is_installed

nextcloud_url="https://download.nextcloud.com/server/releases/nextcloud-35.0.1.tar.bz2"

# Xray 多文件配置目录
xray_config_dir="/usr/local/etc/xray/config.d"
# 兼容旧版单文件配置（用于迁移检测）
xray_config="/usr/local/etc/xray/config.json"
# 多文件配置路径定义（每隔10，方便插入新配置）
xray_config_log="${xray_config_dir}/00_log.json"
xray_config_dns="${xray_config_dir}/10_dns.json"
xray_config_inbound_reality="${xray_config_dir}/20_inbound_reality.json"
xray_config_inbound_trojan="${xray_config_dir}/21_inbound_trojan.json"
xray_config_inbound_xhttp="${xray_config_dir}/22_inbound_xhttp.json"
xray_config_routing="${xray_config_dir}/50_routing.json"
xray_config_outbound_direct="${xray_config_dir}/60_outbound_direct.json"
xray_config_outbound_block="${xray_config_dir}/69_outbound_block_tail.json"
unset xray_is_installed

temp_dir="/temp_install_update_xray_tls_web"
unset is_installed

#连接配置信息
# 域名列表 两个列表用来区别 www.主域名
unset domain_list
unset true_domain_list
unset domain_config_list
# 域名伪装列表，对应域名列表
unset pretend_list

# 新增：子域名前缀列表
unset subdomain_prefix_list



# XHTTP的path
unset path
# TCP协议的vless uuid
unset xid_1

# trojan 协议的vless uuid
unset xid_2

# XHTTP协议的vless uuid
unset xid_3

unset ipv6_download_domain



# 现在有没有通过脚本启动swap
using_swap_now=0
# 在更新
unset update
# 在 install_update_xray_tls_web 函数中
in_install_update_xray_tls_web=0

#功能性函数：
#定义几个颜色
purple()                           #基佬紫
{
    echo -e "\\033[35;1m${*}\\033[0m"
}
tyblue()                           #天依蓝
{
    echo -e "\\033[36;1m${*}\\033[0m"
}
green()                            #原谅绿
{
    echo -e "\\033[32;1m${*}\\033[0m"
}
yellow()                           #鸭屎黄
{
    echo -e "\\033[33;1m${*}\\033[0m"
}
red()                              #姨妈红
{
    echo -e "\\033[31;1m${*}\\033[0m"
}
blue()                             #蓝色
{
    echo -e "\\033[34;1m${*}\\033[0m"
}
#检查基本命令
check_base_command()
{
    hash -r
    local i
    local temp_command_list=('bash' 'sh' 'command' 'type' 'hash' 'install' 'true' 'false' 'exit' 'echo' 'test' 'sort' 'sed' 'awk' 'grep' 'cut' 'cd' 'rm' 'cp' 'mv' 'head' 'tail' 'uname' 'tr' 'md5sum' 'cat' 'find' 'wc' 'ls' 'mktemp' 'swapon' 'swapoff' 'mkswap' 'chmod' 'chown' 'chgrp' 'export' 'tar' 'gzip' 'mkdir' 'arch' 'uniq' 'dd' 'env')
    for i in "${temp_command_list[@]}"
    do
        if ! command -V "${i}" > /dev/null; then
            red "命令\"${i}\"未找到"
            red "不是标准的Linux系统"
            exit 1
        fi
    done
}
check_sudo()
{
    if [ "${SUDO_GID:-}" ] && [ "${SUDO_COMMAND:-}" ] && [ "${SUDO_USER:-}" ] && [ "${SUDO_UID:-}" ]; then
        if [ "${SUDO_USER:-}" = "root" ] && [ "${SUDO_UID:-}" = "0" ]; then
            #it's root using sudo, no matter it's using sudo or not, just fine
            return 0
        fi
        if [ -n "${SUDO_COMMAND:-}" ]; then
            #it's a normal user doing "sudo su", or `sudo -i` or `sudo -s`, or `sudo su acmeuser1`
            echo "${SUDO_COMMAND:-}" | grep -- "/bin/su\$" >/dev/null 2>&1 || echo "${SUDO_COMMAND:-}" | grep -- "/bin/su " >/dev/null 2>&1 || grep "^${SUDO_COMMAND:-}\$" /etc/shells >/dev/null 2>&1
            return $?
        fi
        #otherwise
        return 1
    fi
    return 0
}
#版本比较函数
version_ge()
{
    test "$(echo -e "$1\\n$2" | sort -rV | head -n 1)" == "$1"
}
#检查脚本更新
check_script_update()
{
    [ "$(md5sum "${BASH_SOURCE[0]}" | awk '{print $1}')" == "$(md5sum <(wget -O - "https://github.com/ywm/Xray-script/raw/main/Xray-TLS+Web-setup.sh") | awk '{print $1}')" ] && return 1 || return 0
}
#更新脚本
update_script()
{
    if wget -O "${BASH_SOURCE[0]}" "https://github.com/ywm/Xray-script/raw/main/Xray-TLS+Web-setup.sh" || wget -O "${BASH_SOURCE[0]}" "https://github.com/ywm/Xray-script/raw/main/Xray-TLS+Web-setup.sh"; then
        green "脚本更新完成，请重新运行脚本！"
        exit 0
    else
        red "更新脚本失败！"
        exit 1
    fi
}
ask_update_script()
{
    if check_script_update; then
        green "脚本可升级"
        ask_if "是否升级脚本？[y/n]" && update_script
    else
        green "脚本已经是最新版本"
    fi
}
ask_update_script_force()
{
    if check_script_update; then
        green "脚本可升级"
        if ask_if "是否升级脚本？[y/n]"; then
            update_script
        else
            red "请先更新脚本"
            exit 0
        fi
    else
        green "脚本已经是最新版本"
    fi
}
redhat_install()
{
    if $dnf_no_install_recommends -y install "$@"; then
        return 0
    fi


    if $dnf --help | grep -q "\\-\\-enablerepo="; then
        local enable_repo="--enablerepo="
    else
        local enable_repo="--enablerepo "
    fi
    if $dnf --help | grep -q "\\-\\-disablerepo="; then
        local disable_repo="--disablerepo="
    else
        local disable_repo="--disablerepo "
    fi
    if [[ "$release" == "centos-stream" ]]; then
        local epel_repo="epel,epel-next"
    elif [[ "$release" == "oracle" ]]; then
        if version_ge "$systemVersion" 9; then
            local epel_repo="ol9_developer_EPEL"
        elif version_ge "$systemVersion" 8; then
            local epel_repo="ol8_developer_EPEL"
        elif version_ge "$systemVersion" 7; then
            local epel_repo="ol7_developer_EPEL"
        else
            local epel_repo="epel"
        fi
    else
        local epel_repo="epel"
    fi


    if [[ "$release" == "fedora" ]]; then
        if $dnf_no_install_recommends -y ${enable_repo}"remi" install "$@"; then
            return 0
        fi
    else
        if $dnf_no_install_recommends -y ${enable_repo}"${epel_repo}" install "$@"; then
            return 0
        fi
        if $dnf_no_install_recommends -y ${enable_repo}"${epel_repo},powertools" install "$@" || $dnf_no_install_recommends -y ${enable_repo}"${epel_repo},PowerTools" install "$@"; then
            return 0
        fi
    fi
    if $dnf_no_install_recommends -y ${enable_repo}"*" ${disable_repo}"*-debug,*-debuginfo,*-source" install "$@"; then
        return 0
    fi
    if $dnf_no_install_recommends -y ${enable_repo}"*" install "$@"; then
        return 0
    fi
    return 1
}
#安装单个重要依赖
test_important_dependence_installed()
{
    local temp_exit_code=1
    if [[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]; then
        if LANG="en_US.UTF-8" LANGUAGE="en_US:en" dpkg -s "$1" 2>/dev/null | grep -qi 'status[ '$'\t]*:[ '$'\t]*install[ '$'\t]*ok[ '$'\t]*installed[ '$'\t]*$'; then
            if LANG="en_US.UTF-8" LANGUAGE="en_US:en" apt-mark manual "$1" | grep -qi 'set[ '$'\t]*to[ '$'\t]*manually[ '$'\t]*installed'; then
                temp_exit_code=0
            else
                red "安装依赖 \"$1\" 出错！"
                green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
                yellow "按回车键继续或者Ctrl+c退出"
                read -r -s -n 1 || true
            fi
        elif $apt_no_install_recommends -y install "$1"; then
            temp_exit_code=0
        else
            $apt update
            $apt_no_install_recommends -y -f install
            $apt_no_install_recommends -y install "$1" && temp_exit_code=0
        fi
    else
        if rpm -q "$2" > /dev/null 2>&1; then
            if [ "$dnf" == "microdnf" ]; then
                redhat_install dnf
                dnf="dnf"
                dnf_no_install_recommends="dnf --setopt install_weak_deps=0"
            fi
            if [ "$dnf" == "dnf" ]; then
                dnf mark install "$2" && temp_exit_code=0
            else
                yumdb set reason user "$2" && temp_exit_code=0
            fi
        elif redhat_install "$2"; then
            temp_exit_code=0
        fi
    fi
    return $temp_exit_code
}
check_important_dependence_installed()
{
    if ! test_important_dependence_installed "$@"; then
        if [[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]; then
            red "重要组件\"$1\"安装失败！！"
        else
            red "重要组件\"$2\"安装失败！！"
        fi
        yellow "按回车键继续或者Ctrl+c退出"
        read -r -s -n 1 || true
    fi
}
#安装依赖
install_dependence()
{
    if [[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]; then
        if ! $apt_no_install_recommends -y install "$@"; then
            $apt update
            $apt_no_install_recommends -y -f install
            if ! $apt_no_install_recommends -y install "$@"; then
                yellow "依赖安装失败！！"
                green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
                yellow "按回车键继续或者Ctrl+c退出"
                read -r -s -n 1 || true
            fi
        fi
    else
        if ! redhat_install "$@"; then
            yellow "依赖安装失败！！"
            green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
            yellow "按回车键继续或者Ctrl+c退出"
            read -r -s -n 1 || true
        fi
    fi
}
# 安全停止服务（服务不存在时不报错）
safe_stop()
{
    systemctl stop "$@" 2>/dev/null || true
}
# 安全禁用服务（服务不存在时不报错）
safe_disable()
{
    systemctl disable "$@" 2>/dev/null || true
}
# 防止apt卸载时自动安装替代软件
apt_purge()
{
    # 收集实际安装的包
    local pkgs_to_remove=()
    for pkg in "$@"; do
        if dpkg -l "$pkg" 2>/dev/null | grep -q '^ii'; then
            pkgs_to_remove+=("$pkg")
        fi
    done

    # 没有包需要删除
    [ ${#pkgs_to_remove[@]} -eq 0 ] && return 0

    # 执行删除
    mv /etc/apt/sources.list /etc/apt/sources.list.bak 2>/dev/null || true
    mv /etc/apt/sources.list.d /etc/apt/sources.list.d.bak 2>/dev/null || true
    $apt -y --allow-change-held-packages purge "${pkgs_to_remove[@]}" 2>/dev/null || true
    mv /etc/apt/sources.list.bak /etc/apt/sources.list 2>/dev/null || true
    mv /etc/apt/sources.list.d.bak /etc/apt/sources.list.d 2>/dev/null || true
    return 0
}
apt_auto_remove_purge()
{
    # 收集实际安装的包
    local pkgs_to_remove=()
    for pkg in "$@"; do
        if dpkg -l "$pkg" 2>/dev/null | grep -q '^ii'; then
            pkgs_to_remove+=("$pkg")
        fi
    done

    # 没有包需要删除
    [ ${#pkgs_to_remove[@]} -eq 0 ] && return 0

    # 执行删除
    mv /etc/apt/sources.list /etc/apt/sources.list.bak 2>/dev/null || true
    mv /etc/apt/sources.list.d /etc/apt/sources.list.d.bak 2>/dev/null || true
    $apt -y --auto-remove --allow-change-held-packages purge "${pkgs_to_remove[@]}" 2>/dev/null || true
    mv /etc/apt/sources.list.bak /etc/apt/sources.list 2>/dev/null || true
    mv /etc/apt/sources.list.d.bak /etc/apt/sources.list.d 2>/dev/null || true
    return 0
}
#安装epel源
install_epel()
{
    if [[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]; then
        return
    fi

    local ret=0
    if [[ "$release" == "fedora" ]]; then
        return
    elif [[ "$release" == "centos-stream" ]]; then
        if version_ge "$systemVersion" 10; then
            ret=-1
        elif version_ge "$systemVersion" 9; then
            check_important_dependence_installed "" dnf-plugins-core
            dnf config-manager --set-enabled crb || ret=-1
            redhat_install "https://dl.fedoraproject.org/pub/epel/epel-release-latest-9.noarch.rpm" "https://dl.fedoraproject.org/pub/epel/epel-next-release-latest-9.noarch.rpm" || ret=-1
        elif version_ge "$systemVersion" 8; then
            check_important_dependence_installed "" dnf-plugins-core
            dnf config-manager --set-enabled powertools || dnf config-manager --set-enabled PowerTools || ret=-1
            redhat_install epel-release epel-next-release || ret=-1
        else
            ret=-1
        fi
    elif [[ "$release" == "centos" ]]; then
        if version_ge "$systemVersion" 9; then
            ret=-1
        elif version_ge "$systemVersion" 8; then
            check_important_dependence_installed "" dnf-plugins-core
            dnf config-manager --set-enabled powertools || dnf config-manager --set-enabled PowerTools || ret=-1
            redhat_install epel-release || ret=-1
        elif version_ge "$systemVersion" 7; then
            redhat_install epel-release || ret=-1
        elif version_ge "$systemVersion" 6; then
            redhat_install epel-release || ret=-1
        else
            ret=-1
        fi
    elif [[ "$release" == "oracle" ]]; then
        if version_ge "$systemVersion" 9; then
            ret=-1
        elif version_ge "$systemVersion" 8; then
            redhat_install oracle-epel-release-el8 || ret=-1
        elif version_ge "$systemVersion" 7; then
            redhat_install oracle-epel-release-el7 || ret=-1
        else
            ret=-1
        fi
    elif [[ "$release" == "rhel" ]]; then
        if version_ge "$systemVersion" 9; then
            ret=-1
        elif version_ge "$systemVersion" 8; then
            subscription-manager repos --enable "codeready-builder-for-rhel-8-$(arch)-rpms" || ret=-1
            redhat_install "https://dl.fedoraproject.org/pub/epel/epel-release-latest-8.noarch.rpm" || ret=-1
        elif version_ge "$systemVersion" 7; then
            subscription-manager repos --enable "rhel-*-optional-rpms" --enable "rhel-*-extras-rpms" --enable "rhel-ha-for-rhel-*-server-rpms" || ret=-1
            redhat_install "https://dl.fedoraproject.org/pub/epel/epel-release-latest-7.noarch.rpm" || ret=-1
        else
            ret=-1
        fi
    else
        ############
        if [[ "$dnf" == "microdnf" ]]; then
            check_important_dependence_installed "" dnf
            dnf="dnf"
            dnf_no_install_recommends="dnf --setopt install_weak_deps=0"
        fi
        if [[ "$dnf" == "dnf" ]]; then
            check_important_dependence_installed "" dnf-plugins-core
            dnf config-manager --set-enabled powertools || dnf config-manager --set-enabled PowerTools
        fi
        redhat_install epel-release || ret=-1
    fi

    if [ $ret -ne 0 ]; then
        if [[ "$release" == "other-redhat" ]]; then
            if $dnf repolist epel | grep -q epel; then
                return
            fi
            yellow "epel源安装失败，这可能导致之后的安装失败，也可能没有影响[取决于你的系统的repo包含软件是否丰富]"
            echo
            tyblue "除了安装epel源过程出错，也有可能是因为你使用的系统比较冷门导致安装失败"
            tyblue "这种情况下可以手动安装epel源，之后重新运行脚本"
        else
            yellow "epel源安装失败！！"
        fi
        echo
        green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
        yellow "按回车键继续或者Ctrl+c退出"
        read -r -s -n 1 || true
    fi
}
fedora_install_remi()
{
    if [[ "$release" != "fedora" ]]; then
        return
    fi
    if ! redhat_install "https://rpms.remirepo.net/fedora/remi-release-$systemVersion.rpm"; then
        yellow "remi源安装失败！！"
        green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
        yellow "按回车键继续或者Ctrl+c退出"
        read -r -s -n 1 || true
    fi
}
#进入工作目录
enter_temp_dir()
{
    local temp_exit_code=0
    local backup_entry
    # 上次更新失败留下的网站备份不能在重试时被删除。
    for backup_entry in "$temp_dir/domain_backup/"* "$temp_dir/domain_backup/".[!.]* "$temp_dir/domain_backup/"..?*
    do
        if [[ -e "$backup_entry" || -L "$backup_entry" ]]; then
            preserve_domain_backup=1
            red "发现尚未恢复的网站备份，停止更新: ${temp_dir}/domain_backup"
            yellow "请先恢复或另存备份，再移除该备份目录后重试"
            exit 1
        fi
    done
    cd / || temp_exit_code=1
    rm -rf "$temp_dir" || temp_exit_code=1
    mkdir "$temp_dir" || temp_exit_code=1
    cd "$temp_dir" || temp_exit_code=1
    if [ $temp_exit_code -eq 1 ]; then
        yellow "进入临时目录失败"
        tyblue "可能是之前运行脚本中断导致，建议先重启系统，再运行脚本"
        exit 1
    fi
}
#检查是否需要php
check_need_php()
{
    [[ $is_installed -eq 0 ]] && return 1
    local i
    for i in ${pretend_list[@]:-}
    do
        [ "$i" == "2" ] && return 0
    done
    return 1
}
#检查是否需要cloudreve
check_need_cloudreve()
{
    [[ $is_installed -eq 0 ]] && return 1
    local i
    for i in ${pretend_list[@]:-}
    do
        [ "$i" == "1" ] && return 0
    done
    return 1
}
#检查Nginx更新
check_nginx_update()
{
    local nginx_version_now
    local openssl_version_now
    nginx_version_now="nginx-$(${nginx_prefix}/sbin/nginx -V 2>&1 | grep "^nginx version:" | cut -d / -f 2 || true)"
    openssl_version_now="openssl-$(${nginx_prefix}/sbin/nginx -V 2>&1 | grep "^built with OpenSSL" | awk '{print $4}' || true)"

    # ========== 调试输出 ==========
    echo
    tyblue "=========== Nginx 版本检查 ==========="
    tyblue "当前安装的 Nginx 版本：   $nginx_version_now"
    tyblue "脚本目标 Nginx 版本：     $nginx_version"
    echo
    tyblue "当前安装的 OpenSSL 版本： $openssl_version_now"
    tyblue "脚本目标 OpenSSL 版本：   $openssl_version"
    echo
    if [ "$nginx_version_now" == "$nginx_version" ] && [ "$openssl_version_now" == "$openssl_version" ]; then
        green "✓ Nginx 和 OpenSSL 已是最新版本"
        tyblue "========================================="
        echo
        return 1
    else
        yellow "！Nginx 或 OpenSSL 有新版本可用"
        tyblue "========================================="
        echo
        return 0
    fi
}
#检查php更新
check_php_update()
{
    local php_version_now
    php_version_now="php-$(${php_prefix}/bin/php -v | head -n 1 | awk '{print $2}')"
    [ "$php_version_now" == "$php_version" ] && return 1
    return 0
}
swap_on()
{
    if [ $using_swap_now -ne 0 ]; then
        red    "开启swap错误发生"
        green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
        yellow "按回车键继续或者Ctrl+c退出"
        read -r -s -n 1 || true
    fi
    local need_swap_size=$(( $1+$(free -m | sed -n 2p | awk '{print $3}')+$(free -m | sed -n 3p | awk '{print $3}')-$(free -m | sed -n 2p | awk '{print $2}')-$(free -m | sed -n 3p | awk '{print $2}') ))
    if [ $need_swap_size -gt 0 ]; then
        tyblue "可用内存不足$1M，自动申请swap。。"
        if dd if=/dev/zero of=${temp_dir}/swap bs=1M count=$need_swap_size && chmod 0600 ${temp_dir}/swap && mkswap ${temp_dir}/swap && swapon ${temp_dir}/swap; then
            using_swap_now=1
        else
            rm -rf ${temp_dir}/swap
            red    "开启swap失败！"
            yellow "可能是机器内存和硬盘空间都不足"
            green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
            yellow "按回车键继续或者Ctrl+c退出"
            read -r -s -n 1 || true
        fi
    fi
}
swap_off()
{
    if [[ $using_swap_now -eq 1 ]]; then
        tyblue "正在恢复swap。。。"
        if swapoff ${temp_dir}/swap && rm -rf ${temp_dir}/swap; then
            using_swap_now=0
        else
            red    "关闭swap失败！"
            green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
            yellow "按回车键继续或者Ctrl+c退出"
            read -r -s -n 1 || true
        fi
    fi
}
#启用/禁用php cloudreve
turn_on_off_php()
{
    if check_need_php; then
        systemctl start php-fpm
        systemctl enable php-fpm
    else
        safe_stop php-fpm
        safe_disable php-fpm
    fi
}
turn_on_off_cloudreve()
{
    if check_need_cloudreve; then
        systemctl start cloudreve
        systemctl enable cloudreve
    else
        safe_stop cloudreve
        safe_disable cloudreve
    fi
}
let_change_cloudreve_domain()
{
    tyblue "----------- 请打开\"https://${domain_list[$1]}\"修改Cloudreve站点信息 ---------"
    tyblue "  1. 登陆帐号"
    tyblue "  2. 右上角头像 -> 管理面板"
    tyblue "  3. 左侧的参数设置 -> 站点信息"
    tyblue "  4. 站点URL改为\"https://${domain_list[$1]}\" -> 往下拉点击保存"
    sleep 15s
    echo -e "\\n\\n"
    tyblue "按两次回车键以继续。。。"
    read -r -s -n 1 || true
    read -r -s -n 1 || true
}
ask_if()
{
    local choice=""
    while [ "$choice" != "y" ] && [ "$choice" != "n" ]
    do
        tyblue "$1"
        read choice
    done
    [ $choice == y ] && return 0
    return 1
}
#卸载函数
remove_xray()
{
    if ! bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ remove --purge; then
        safe_stop xray
        safe_disable xray
        rm -rf /usr/local/bin/xray
        rm -rf /usr/local/etc/xray
        rm -rf /etc/systemd/system/xray.service
        rm -rf /etc/systemd/system/xray@.service
        rm -rf /etc/systemd/system/xray.service.d
        rm -rf /etc/systemd/system/xray@.service.d
        rm -rf /var/log/xray
        systemctl daemon-reload
    fi
    # 确保多文件配置目录被删除
    rm -rf "$xray_config_dir"
    rm -f "$xray_config"
    xray_is_installed=0
    is_installed=0
}
remove_nginx()
{
    local mode="${1:-}"
    local backup_dir=""
    safe_stop nginx
    safe_disable nginx
    rm -rf $nginx_service
    systemctl daemon-reload
    if [ -d "${nginx_prefix}" ]; then
        # 始终保留 custom.d 和 certs；非彻底卸载(--purge)时一并保留订阅与分享相关数据
        backup_dir="$(mktemp -d /tmp/nginx_custom_backup.XXXXXX)"
        if [ -e "${nginx_prefix}/custom.d" ]; then
            mv "${nginx_prefix}/custom.d" "${backup_dir}/"
        fi
        if [ -e "${nginx_prefix}/certs" ]; then
            mv "${nginx_prefix}/certs" "${backup_dir}/"
        fi
        if [ "$mode" != "--purge" ]; then
            if [ -e "${nginx_prefix}/sub_token.txt" ]; then
                mv "${nginx_prefix}/sub_token.txt" "${backup_dir}/"
            fi
            if [ -e "${nginx_prefix}/share_links.txt" ]; then
                mv "${nginx_prefix}/share_links.txt" "${backup_dir}/"
            fi
            if [ -e "${nginx_prefix}/qrcodes" ]; then
                mv "${nginx_prefix}/qrcodes" "${backup_dir}/"
            fi
            if [ -e "${nginx_prefix}/html/subs" ]; then
                mv "${nginx_prefix}/html/subs" "${backup_dir}/subs"
            fi
        fi

        rm -rf "${nginx_prefix}"

        mkdir -p "${nginx_prefix}"
        if [ -e "${backup_dir}/custom.d" ]; then
            mv "${backup_dir}/custom.d" "${nginx_prefix}/"
        fi
        if [ -e "${backup_dir}/certs" ]; then
            mv "${backup_dir}/certs" "${nginx_prefix}/"
        fi
        if [ "$mode" != "--purge" ]; then
            if [ -e "${backup_dir}/sub_token.txt" ]; then
                mv "${backup_dir}/sub_token.txt" "${nginx_prefix}/"
            fi
            if [ -e "${backup_dir}/share_links.txt" ]; then
                mv "${backup_dir}/share_links.txt" "${nginx_prefix}/"
            fi
            if [ -e "${backup_dir}/qrcodes" ]; then
                mv "${backup_dir}/qrcodes" "${nginx_prefix}/"
            fi
            if [ -e "${backup_dir}/subs" ]; then
                mkdir -p "${nginx_prefix}/html"
                mv "${backup_dir}/subs" "${nginx_prefix}/html/"
            fi
        fi
        rm -rf "${backup_dir}"
    fi
    nginx_is_installed=0
    is_installed=0
}
remove_php()
{
    safe_stop php-fpm
    safe_disable php-fpm
    rm -rf $php_service
    systemctl daemon-reload
    rm -rf ${php_prefix}
    php_is_installed=0
}
remove_cloudreve()
{
    safe_stop cloudreve
    safe_disable cloudreve
    rm -rf $cloudreve_service
    systemctl daemon-reload
    rm -rf ${cloudreve_prefix}
    cloudreve_is_installed=0
}
#备份域名伪装网站
backup_domains_web()
{
    local i source_path
    mkdir "${temp_dir}/domain_backup"
    # 备份开始后，任何中途失败都必须保留尚未恢复的网站数据。
    preserve_domain_backup=1
    for i in "${true_domain_list[@]:-}"
    do
        [[ -n "$i" ]] || continue
        source_path="${nginx_prefix}/html/${i}"
        if [[ ! -e "$source_path" && ! -L "$source_path" ]]; then
            yellow "网站目录不存在，跳过备份: ${source_path}"
            continue
        fi
        if [ "${1:-}" == "cp" ]; then
            if ! cp -rf "$source_path" "${temp_dir}/domain_backup"; then
                red "网站备份失败，更新中止: ${source_path}"
                return 1
            fi
        else
            if ! mv "$source_path" "${temp_dir}/domain_backup"; then
                red "网站备份失败，更新中止: ${source_path}"
                return 1
            fi
        fi
    done
    return 0
}
# 恢复域名伪装网站；空备份是正常情况，实际恢复失败则保留备份。
restore_domains_web()
{
    local backup_dir="${temp_dir}/domain_backup"
    local entry count=0
    preserve_domain_backup=1
    if [[ ! -d "$backup_dir" ]]; then
        red "网站备份目录不存在，更新中止: ${backup_dir}"
        return 1
    fi
    for entry in "$backup_dir/"* "$backup_dir/".[!.]* "$backup_dir/"..?*
    do
        [[ -e "$entry" || -L "$entry" ]] || continue
        if ! mv "$entry" "${nginx_prefix}/html/"; then
            red "网站恢复失败，更新中止；剩余备份保留在: ${backup_dir}"
            return 1
        fi
        count=$((count + 1))
    done
    preserve_domain_backup=0
    if [[ "$count" -eq 0 ]]; then
        yellow "没有需要恢复的本地网站备份，跳过恢复"
    else
        green "已恢复 ${count} 个网站备份"
    fi
    return 0
}
#获取配置信息
get_config_info()
{
    [[ $is_installed -eq 0 ]] && return

    # 检测并迁移旧版单文件配置
    if [ -f "$xray_config" ] && [ ! -d "$xray_config_dir" ]; then
        yellow "检测到旧版单文件配置，将在下次重新配置时自动迁移到多文件配置"
    fi

    # 优先从多文件配置读取
    if [ -d "$xray_config_dir" ]; then
        # 读取 REALITY UUID (从 20_inbound_reality.json)
        if [ -f "$xray_config_inbound_reality" ]; then
            xid_1="$(grep '"id"' "$xray_config_inbound_reality" 2>/dev/null | head -n 1 | cut -d : -f 2 | cut -d \" -f 2 || true)"
            reality_private_key="$(grep '"privateKey"' "$xray_config_inbound_reality" 2>/dev/null | cut -d : -f 2 | cut -d \" -f 2 || true)"
            reality_server_names="$(grep '"serverNames"' "$xray_config_inbound_reality" 2>/dev/null | sed 's/.*\[//;s/\].*//' | tr ',' ' ' | sed 's/"//g' || true)"
            reality_short_ids="$(grep '"shortIds"' "$xray_config_inbound_reality" 2>/dev/null | sed 's/.*\[//;s/\].*//' | tr ',' ' ' | awk '{$1=$1; print}' || true)"
        fi
        
        # 读取 Trojan 密码 (从 21_inbound_trojan.json)
        if [ -f "$xray_config_inbound_trojan" ]; then
            xid_2="$(grep '"password"' "$xray_config_inbound_trojan" 2>/dev/null | head -n1 | cut -d : -f 2 | cut -d \" -f 2 || true)"
        fi

        # 读取 XHTTP UUID 和 path (从 22_inbound_xhttp.json)
        if [ -f "$xray_config_inbound_xhttp" ]; then
            xid_3="$(grep '"id"' "$xray_config_inbound_xhttp" 2>/dev/null | head -n 1 | cut -d : -f 2 | cut -d \" -f 2 || true)"
            path="$(grep '"path"' "$xray_config_inbound_xhttp" 2>/dev/null | head -n 1 | cut -d : -f 2 | cut -d \" -f 2 || true)"
            if [ -f "/usr/local/etc/xray/vlessenc_keys.json" ]; then
                if command -v jq &>/dev/null; then
                    xhttp_encryption="$(jq -r '.encryption' /usr/local/etc/xray/vlessenc_keys.json 2>/dev/null || true)"
                    xhttp_decryption="$(jq -r '.decryption' /usr/local/etc/xray/vlessenc_keys.json 2>/dev/null || true)"
                else
                    xhttp_encryption="$(grep '"encryption"' /usr/local/etc/xray/vlessenc_keys.json 2>/dev/null | cut -d : -f 2 | cut -d \" -f 2 | tr -d '[:space:]' || true)"
                    xhttp_decryption="$(grep '"decryption"' /usr/local/etc/xray/vlessenc_keys.json 2>/dev/null | cut -d : -f 2 | cut -d \" -f 2 | tr -d '[:space:]' || true)"
                fi

            fi
            # 如果密钥丢失或解析失败（为空），且 xray 二进制存在，尝试生成
            if { [ -z "$xhttp_encryption" ] || [ -z "$xhttp_decryption" ]; } && [ -f "/usr/local/bin/xray" ]; then
                local temp_keys vlessenc_section=""
                temp_keys=$(/usr/local/bin/xray vlessenc 2>/dev/null || true)
                if echo "$temp_keys" | grep -q 'ML-KEM-768'; then
                    vlessenc_section="$(echo "$temp_keys" | sed -n '/ML-KEM-768/,/^$/p')"
                elif echo "$temp_keys" | grep -q 'X25519'; then
                    vlessenc_section="$(echo "$temp_keys" | sed -n '/X25519/,/^$/p')"
                fi
                if [ -n "$vlessenc_section" ]; then
                    xhttp_encryption="$(echo "$vlessenc_section" | grep '"encryption"' | head -n 1 | cut -d : -f 2 | cut -d \" -f 2 | tr -d '[:space:]' || true)"
                    xhttp_decryption="$(echo "$vlessenc_section" | grep '"decryption"' | head -n 1 | cut -d : -f 2 | cut -d \" -f 2 | tr -d '[:space:]' || true)"
                    # 将提取出的干净密钥写入标准的 JSON 文件中，以便后续 jq 或 grep 可以正常解析
                    if [ -n "$xhttp_encryption" ] && [ -n "$xhttp_decryption" ]; then
                        cat > /usr/local/etc/xray/vlessenc_keys.json <<EOF
{
  "encryption": "$xhttp_encryption",
  "decryption": "$xhttp_decryption"
}
EOF
                    fi
                fi
            fi
        fi
    else
        # 兼容旧版单文件配置
        xid_1="$(grep '"id"' "$xray_config" 2>/dev/null | head -n 1 | cut -d : -f 2 | cut -d \" -f 2 || true)"
        xid_2="$(grep -A10 '"protocol"[ '$'\t]*:[ '$'\t]*"trojan"' "$xray_config" 2>/dev/null | grep '"password"' 2>/dev/null | head -n1 | cut -d : -f 2 | cut -d \" -f 2 || true)"
        xid_3="$(grep '"id"' "$xray_config" 2>/dev/null | tail -n 1 | cut -d : -f 2 | cut -d \" -f 2 || true)"
        reality_private_key="$(grep '"privateKey"' "$xray_config" 2>/dev/null | cut -d : -f 2 | cut -d \" -f 2 || true)"
        reality_server_names="$(grep '"serverNames"' "$xray_config" 2>/dev/null | sed 's/.*\[//;s/\].*//' | tr ',' ' ' | sed 's/"//g' || true)"
        reality_short_ids="$(grep '"shortIds"' "$xray_config" 2>/dev/null | sed 's/.*\[//;s/\].*//' | tr ',' ' ' | awk '{$1=$1; print}' || true)"
        path="$(grep '"path"' "$xray_config" 2>/dev/null | tail -n 1 | cut -d : -f 2 | cut -d \" -f 2 || true)"
    fi

    # 生成 Password
    if [ -n "$reality_private_key" ] && [ -f "/usr/local/bin/xray" ]; then
        # 先测试 xray x25519 无参数（生成新密钥对），验证 xray 二进制本身是否正常
        local test_output
        test_output=$(/usr/local/bin/xray x25519 2>/dev/null || true)

        # 再用 -i 从已有私钥派生 Password
        reality_password=$(/usr/local/bin/xray x25519 -i "$reality_private_key" 2>/dev/null | awk '/^Password/ {print $(NF)}' || true)
    fi

    # 读取域名配置
    domain_list=($(grep "^#domain_list=" $nginx_config 2>/dev/null | cut -d = -f 2 || true))
    true_domain_list=($(grep "^#true_domain_list=" $nginx_config 2>/dev/null | cut -d = -f 2 || true))
    domain_config_list=($(grep "^#domain_config_list=" $nginx_config 2>/dev/null | cut -d = -f 2 || true))
    pretend_list=($(grep "^#pretend_list=" $nginx_config 2>/dev/null | cut -d = -f 2 || true))
    subdomain_prefix_list=($(grep "^#subdomain_prefix_list=" $nginx_config 2>/dev/null | cut -d = -f 2 || true))

    # 如果 nginx.conf 中没有域名信息，尝试从其他来源恢复
    if [[ ${#domain_list[@]} -eq 0 ]] && [[ -n "${reality_server_names:-}" ]]; then
        # 从 reality_server_names 获取第一个域名作为主域名
        local main_domain="${reality_server_names%% *}"
        if [[ -n "$main_domain" ]]; then
            # 假设三个域名相同（常见配置）
            domain_list=("$main_domain" "$main_domain" "$main_domain")
            true_domain_list=("$main_domain" "$main_domain" "$main_domain")
        fi
    fi

    # 读取 IPv6 下行域名
    ipv6_download_domain="$(grep "^#ipv6_download_domain=" $nginx_config 2>/dev/null | cut -d = -f 2 || true)"
    # 读取 XHTTP 优选/伪装域名
    xhttp_cdn_domain="$(grep "^#xhttp_cdn_domain=" $nginx_config 2>/dev/null | cut -d = -f 2 || true)"
    if [ -z "$ipv6_download_domain" ] || [ "$ipv6_download_domain" = "[2606:4700:4700::1111]" ]; then
        ipv6_download_domain="ipv6.cloudflare.com"
    fi

}



gen_cflags()
{
    cflags=('-g0' '-O3')
    if gcc -v --help 2>&1 | grep -qw "\\-fstack\\-reuse"; then
        cflags+=('-fstack-reuse=all')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fdwarf2\\-cfi\\-asm"; then
        cflags+=('-fdwarf2-cfi-asm')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fplt"; then
        cflags+=('-fplt')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-ftrapv"; then
        cflags+=('-fno-trapv')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fexceptions"; then
        cflags+=('-fno-exceptions')
    elif gcc -v --help 2>&1 | grep -qw "\\-fhandle\\-exceptions"; then
        cflags+=('-fno-handle-exceptions')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-funwind\\-tables"; then
        cflags+=('-fno-unwind-tables')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fasynchronous\\-unwind\\-tables"; then
        cflags+=('-fno-asynchronous-unwind-tables')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fstack\\-check"; then
        cflags+=('-fno-stack-check')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fstack\\-clash\\-protection"; then
        cflags+=('-fno-stack-clash-protection')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fstack\\-protector"; then
        cflags+=('-fno-stack-protector')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fcf\\-protection="; then
        cflags+=('-fcf-protection=none')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fsplit\\-stack"; then
        cflags+=('-fno-split-stack')
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-fsanitize"; then
        > temp.c
        if gcc -E -fno-sanitize=all temp.c >/dev/null 2>&1; then
            cflags+=('-fno-sanitize=all')
        fi
        rm temp.c
    fi
    if gcc -v --help 2>&1 | grep -qw "\\-finstrument\\-functions"; then
        cflags+=('-fno-instrument-functions')
    fi
}
gen_cxxflags()
{
    cxxflags=('-g0' '-O3')
    if g++ -v --help 2>&1 | grep -qw "\\-fstack\\-reuse"; then
        cxxflags+=('-fstack-reuse=all')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-fdwarf2\\-cfi\\-asm"; then
        cxxflags+=('-fdwarf2-cfi-asm')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-fplt"; then
        cxxflags+=('-fplt')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-ftrapv"; then
        cxxflags+=('-fno-trapv')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-fstack\\-check"; then
        cxxflags+=('-fno-stack-check')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-fstack\\-clash\\-protection"; then
        cxxflags+=('-fno-stack-clash-protection')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-fstack\\-protector"; then
        cxxflags+=('-fno-stack-protector')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-fcf\\-protection="; then
        cxxflags+=('-fcf-protection=none')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-fsplit\\-stack"; then
        cxxflags+=('-fno-split-stack')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-fsanitize"; then
        > temp.cpp
        if g++ -E -fno-sanitize=all temp.cpp >/dev/null 2>&1; then
            cxxflags+=('-fno-sanitize=all')
        fi
        rm temp.cpp
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-finstrument\\-functions"; then
        cxxflags+=('-fno-instrument-functions')
    fi
    if g++ -v --help 2>&1 | grep -qw "\\-fvtable\\-verify"; then
        cxxflags+=('-fvtable-verify=none')
    fi
}

check_base_command
if [[ ! -f '/etc/os-release' ]]; then
    red "系统版本太老，Xray官方脚本不支持"
    exit 1
fi
if [[ -f /.dockerenv ]] || grep -q 'docker\|lxc' /proc/1/cgroup && [[ "$(type -P systemctl)" ]]; then
    true
elif [[ -d /run/systemd/system ]] || grep -q systemd <(ls -l /sbin/init); then
    true
else
    red "仅支持使用systemd的系统！"
    exit 1
fi
if [[ ! -d /dev/shm ]]; then
    red "/dev/shm不存在，不支持的系统"
    exit 1
fi
if [[ "$(type -P apt)" ]] || [ "$(type -P apt-get)" ]; then
    if [[ "$(type -P dnf)" ]] || [[ "$(type -P microdnf)" ]] || [[ "$(type -P yum)" ]]; then
        red "同时存在 apt/apt-get 和 dnf/microdnf/yum"
        red "不支持的系统！"
        exit 1
    fi
    release="other-debian"
    dnf="true"
    dnf_no_install_recommends="true"
    if [[ "$(type -P apt)" ]]; then
        apt="apt"
    else
        apt="apt-get"
    fi
    apt_no_install_recommends="$apt --no-install-recommends"
elif [[ "$(type -P dnf)" ]] || [[ "$(type -P microdnf)" ]] || [[ "$(type -P yum)" ]]; then
    release="other-redhat"
    apt="true"
    apt_no_install_recommends="true"
    if [[ "$(type -P dnf)" ]]; then
        dnf="dnf"
    elif [[ "$(type -P microdnf)" ]]; then
        dnf="microdnf"
    else
        dnf="yum"
    fi
    if $dnf --help | grep -q "\\-\\-setopt="; then
        dnf_no_install_recommends="$dnf --setopt=install_weak_deps=0"
    else
        dnf_no_install_recommends="$dnf --setopt install_weak_deps=0"
    fi
else
    red "apt,apt-get,dnf,microdnf,yum命令均不存在"
    red "不支持的系统"
    exit 1
fi
if [[ -z "${BASH_SOURCE[0]}" ]]; then
    red "请以文件的形式运行脚本，或不支持的bash版本"
    exit 1
fi
if [ "$EUID" != "0" ]; then
    red "请用root用户运行此脚本！！"
    exit 1
fi
if ! check_sudo; then
    yellow "检测到正在使用sudo！"
    yellow "acme.sh不支持sudo，请使用root用户运行此脚本"
    tyblue "详情请见：https://github.com/acmesh-official/acme.sh/wiki/sudo"
    exit 1
fi
if systemctl cat ssh > /dev/null; then
    ssh_service="ssh"
else
    ssh_service="sshd"
fi
[ -e $nginx_config ] && nginx_is_installed=1 || nginx_is_installed=0
[ -e ${php_prefix}/php-fpm.service.default ] && php_is_installed=1 || php_is_installed=0
[ -e ${cloudreve_prefix}/cloudreve.db ] && cloudreve_is_installed=1 || cloudreve_is_installed=0
[ -e /usr/local/bin/xray ] && xray_is_installed=1 || xray_is_installed=0
([ $xray_is_installed -eq 1 ] && [[ $nginx_is_installed -eq 1 ]]) && is_installed=1 || is_installed=0
cpu_thread_num="$(grep '^processor' /proc/cpuinfo | uniq | wc -l || true)"
if [ -z "$cpu_thread_num" ] || [ $cpu_thread_num -lt 1 ]; then
    red "获取CPU线程数失败！"
    exit 1
fi
case "$(uname -m)" in
    'amd64' | 'x86_64')
        machine='amd64'
        ;;
    'armv5tel')
        machine='armv5'
        ;;
    'armv6l')
        machine='armv6'
        ;;
    'armv7' | 'armv7l')
        machine='armv7'
        ;;
    'armv8' | 'aarch64')
        machine='arm64'
        ;;
    *)
        machine=''
        ;;
esac

#获取系统版本信息
get_system_info()
{
    timezone="$(ls -l /etc/localtime | awk -F zoneinfo/ '{print $NF}' || true)"
    if [[ ! -L /etc/localtime ]] || [ "$timezone" == "" ]; then
        yellow "获取时区失败！"
        green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
        yellow "按回车键继续或者Ctrl+c退出"
        read -r -s -n 1 || true
    fi
    if bash -c "echo $(grep '^[ '$'\t]*ID[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)" | grep -qiw ubuntu; then
        release="ubuntu"
    elif bash -c "echo $(grep '^[ '$'\t]*ID[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)" | grep -qiw debian; then
        release="debian"
    elif bash -c "echo $(grep '^[ '$'\t]*ID[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)" | grep -qiw deepin; then
        release="deepin"
    elif bash -c "echo $(grep '^[ '$'\t]*ID[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)" | grep -qiw centos; then
        if bash -c "echo $(grep '^[ '$'\t]*NAME[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)" | grep -qiw stream; then
            release="centos-stream"
        else
            release="centos"
        fi
    elif bash -c "echo $(grep '^[ '$'\t]*ID[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)" | grep -qiw fedora; then
        release="fedora"
    elif bash -c "echo $(grep '^[ '$'\t]*NAME[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)" | grep -qiw oracle; then
        release="oracle"
    elif bash -c "echo $(grep '^[ '$'\t]*ID[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)" | grep -qiw rhel; then
        release="rhel"
    elif bash -c "echo $(grep '^[ '$'\t]*ID[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)" | grep -qiw redhatenterprise; then
        release="rhel"
    fi
    systemVersion="$(bash -c "echo $(grep '^[ '$'\t]*VERSION_ID[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)")"
    if [ "$(bash -c "echo $(grep '^[ '$'\t]*ID[ '$'\t]*=' /etc/os-release | cut -d = -f 2-)")" == "" ] || [ "$systemVersion" == "" ]; then
        yellow "获取系统信息失败！"
        green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
        yellow "按回车键继续或者Ctrl+c退出"
        read -r -s -n 1 || true
    fi
}

#检查TCP 80端口和443端口是否被占用
check_port()
{
    green "正在检查端口占用。。。"
    local xray_status=0
    local nginx_status=0
    systemctl -q is-active xray 2>/dev/null && xray_status=1 && safe_stop xray
    systemctl -q is-active nginx 2>/dev/null && nginx_status=1 && safe_stop nginx
    ([ $xray_status -eq 1 ] || [ $nginx_status -eq 1 ]) && sleep 2s
    local check_list=('80' '443')
    local i
    for i in "${check_list[@]}"
    do
        local port_check_result
        port_check_result=$(ss -natl 2>/dev/null | awk '{print $4}' | awk -F : '{print $NF}' | grep -E "^[0-9]+$" | grep -w "${i}" || true)
        if [ -n "$port_check_result" ]; then
            red "TCP:${i}端口被占用！"
            yellow "请用 lsof -i:${i} 命令检查"
            exit 1
        fi
    done
    if [ $xray_status -eq 1 ]; then
        systemctl start xray
    fi
    if [ $nginx_status -eq 1 ]; then
        systemctl start nginx
    fi
    return 0
}

#检查Nginx是否已通过apt/dnf/yum安装
check_nginx_installed_system()
{
    if [[ ! -f /usr/lib/systemd/system/nginx.service ]] && [[ ! -f /lib/systemd/system/nginx.service ]]; then
        return 0
    fi
    red    "------------检测到Nginx已安装，并且会与此脚本冲突------------"
    yellow " 如果您不记得之前有安装过Nginx，那么可能是使用别的一键脚本时安装的"
    yellow " 建议使用纯净的系统运行此脚本"
    echo
    ask_if "是否尝试卸载？[y/n]" || exit 0
    apt_purge '^nginx' '^libnginx'
    $dnf -y remove 'nginx*'
    if [[ ! -f /usr/lib/systemd/system/nginx.service ]] && [[ ! -f /lib/systemd/system/nginx.service ]]; then
        return 0
    fi
    red "卸载失败！"
    yellow "请尝试更换系统，建议使用Ubuntu最新版系统"
    green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
    exit 1
}

#检查SELinux
check_SELinux()
{
    turn_off_selinux()
    {
        if command -V setenforce >/dev/null 2>&1; then
            local selinux_utils_is_installed=1
        else
            local selinux_utils_is_installed=0
            check_important_dependence_installed selinux-utils libselinux-utils
        fi
        setenforce 0
        sed -i 's/^[ \t]*SELINUX[ \t]*=[ \t]*enforcing[ \t]*$/SELINUX=disabled/g' /etc/sysconfig/selinux
        sed -i 's/^[ \t]*SELINUX[ \t]*=[ \t]*enforcing[ \t]*$/SELINUX=disabled/g' /etc/selinux/config
        if [ $selinux_utils_is_installed -eq 0 ]; then
            $dnf -y remove libselinux-utils
            apt_purge selinux-utils
        fi
    }
    if getenforce 2>/dev/null | grep -wqi Enforcing || grep -Eq '^[ '$'\t]*SELINUX[ '$'\t]*=[ '$'\t]*enforcing[ '$'\t]*$' /etc/sysconfig/selinux 2>/dev/null || grep -Eq '^[ '$'\t]*SELINUX[ '$'\t]*=[ '$'\t]*enforcing[ '$'\t]*$' /etc/selinux/config 2>/dev/null; then
        yellow "检测到SELinux已开启，脚本可能无法正常运行"
        if ask_if "尝试关闭SELinux?[y/n]"; then
            turn_off_selinux
        else
            exit 0
        fi
    fi
}

#配置sshd
check_ssh_timeout()
{
    if grep -q "#This file has been edited by Xray-TLS-Web-setup-script" /etc/ssh/sshd_config; then
        return 0
    fi
    echo -e "\\n\\n\\n"
    tyblue "------------------------------------------"
    tyblue " 安装可能需要比较长的时间"
    tyblue " 如果中途断开连接将会很麻烦"
    tyblue " 设置ssh连接超时时间将有效降低断连可能性"
    echo
    ask_if "是否设置ssh连接超时时间？[y/n]" || return 0
    sed -i '/^[ \t]*ClientAliveInterval[ \t]/d' /etc/ssh/sshd_config
    sed -i '/^[ \t]*ClientAliveCountMax[ \t]/d' /etc/ssh/sshd_config
    echo >> /etc/ssh/sshd_config
    echo "ClientAliveInterval 30" >> /etc/ssh/sshd_config
    echo "ClientAliveCountMax 60" >> /etc/ssh/sshd_config
    echo "#This file has been edited by Xray-TLS-Web-setup-script" >> /etc/ssh/sshd_config
    systemctl restart $ssh_service
    green  "----------------------配置完成----------------------"
    tyblue " 请重新连接服务器以让配置生效"
    if [ $in_install_update_xray_tls_web -eq 1 ]; then
        yellow " 重新连接服务器后，请再次运行脚本完成剩余部分的安装/升级"
        yellow " 再次运行脚本时，重复之前选过的选项即可"
        yellow " 按回车键退出。。。。"
        read -r -s -n 1 || true
        exit 0
    fi
    return 0
}

#删除防火墙和阿里云盾
uninstall_firewall()
{
    green "正在删除防火墙。。。"
    ufw disable 2>/dev/null || true
    apt_purge firewalld
    apt_purge ufw
    safe_stop firewalld
    safe_disable firewalld
    $dnf -y remove firewalld 2>/dev/null || true
    green "正在删除阿里云盾和腾讯云盾 (仅对阿里云和腾讯云服务器有效)。。。"
    #阿里云盾
    pkill -9 assist_daemon 2>/dev/null || true
    rm -rf /usr/local/share/assist-daemon
    safe_stop CmsGoAgent
    safe_disable CmsGoAgent
    safe_stop cloudmonitor
    /etc/rc.d/init.d/cloudmonitor remove 2>/dev/null || true
    rm -rf /usr/local/cloudmonitor
    rm -rf /etc/systemd/system/CmsGoAgent.service
    systemctl daemon-reload
    #aliyun-assist
    safe_stop AssistDaemon
    safe_disable AssistDaemon
    safe_stop aliyun
    safe_disable aliyun
    apt_purge aliyun-assist
    $dnf -y remove aliyun_assist 2>/dev/null || true
    rm -rf /usr/local/share/aliyun-assist
    rm -rf /usr/sbin/aliyun_installer
    rm -rf /usr/sbin/aliyun-service
    rm -rf /usr/sbin/aliyun-service.backup
    rm -rf /etc/systemd/system/aliyun.service
    rm -rf /etc/systemd/system/AssistDaemon.service
    systemctl daemon-reload
    #AliYunDun aegis
    pkill -9 AliYunDunUpdate 2>/dev/null || true
    pkill -9 AliYunDun 2>/dev/null || true
    pkill -9 AliHids 2>/dev/null || true
    /etc/init.d/aegis uninstall 2>/dev/null || true
    rm -rf /usr/local/aegis
    rm -rf /etc/init.d/aegis
    rm -rf /etc/rc2.d/S80aegis
    rm -rf /etc/rc3.d/S80aegis
    rm -rf /etc/rc4.d/S80aegis
    rm -rf /etc/rc5.d/S80aegis

    #腾讯云盾
    /usr/local/qcloud/stargate/admin/uninstall.sh 2>/dev/null || true
    /usr/local/qcloud/YunJing/uninst.sh 2>/dev/null || true
    /usr/local/qcloud/monitor/barad/admin/uninstall.sh 2>/dev/null || true
    systemctl daemon-reload
    safe_stop YDService
    safe_disable YDService
    rm -rf /lib/systemd/system/YDService.service
    systemctl daemon-reload
    safe_stop tat_agent
    safe_disable tat_agent
    rm -rf /etc/systemd/system/tat_agent.service
    systemctl daemon-reload
    sed -i 's#/usr/local/qcloud#rcvtevyy4f5d#g' /etc/rc.local 2>/dev/null || true
    sed -i '/rcvtevyy4f5d/d' /etc/rc.local 2>/dev/null || true
    rm -rf $(find /etc/udev/rules.d -iname "*qcloud*" 2>/dev/null)
    pkill -9 watchdog.sh 2>/dev/null || true
    pkill -9 secu-tcs-agent 2>/dev/null || true
    pkill -9 YDService 2>/dev/null || true
    pkill -9 YDLive 2>/dev/null || true
    pkill -9 sgagent 2>/dev/null || true
    pkill -9 tat_agent 2>/dev/null || true
    pkill -9 /usr/local/qcloud 2>/dev/null || true
    pkill -9 barad_agent 2>/dev/null || true
    kill -s 9 "$(ps -aux | grep '/usr/local/qcloud/nv//nv_driver_install_helper\.sh' | awk '{print $2}')" 2>/dev/null || true
    rm -rf /usr/local/qcloud
    rm -rf /usr/local/sa
    rm -rf /usr/local/yd.socket.client
    rm -rf /usr/local/yd.socket.server
    mkdir /usr/local/qcloud
    mkdir /usr/local/qcloud/action
    mkdir /usr/local/qcloud/action/login_banner.sh
    mkdir /usr/local/qcloud/action/action.sh
    if [[ "$(type -P uname)" ]] && uname -a | grep solaris >/dev/null; then
        crontab -l 2>/dev/null | sed "/qcloud/d" | crontab -- 2>/dev/null || true
    else
        crontab -l 2>/dev/null | sed "/qcloud/d" | crontab - 2>/dev/null || true
    fi

    # Huawei Cloud
    rm -rf /CloudResetPwdUpdateAgent
    rm -rf /etc/init.d/HSSInstall
    rm -rf /usr/local/uniagent
    pkill -9 uniagent 2>/dev/null || true
}

#升级系统组件
doupdate()
{
    updateSystem()
    {
        check_important_dependence_installed "ubuntu-release-upgrader-core"
        echo -e "\\n\\n\\n"
        tyblue "------------------请选择升级系统版本--------------------"
        tyblue " 1. beta版(测试版)          当前版本号：22.10"
        tyblue " 2. release版(稳定版)       当前版本号：22.10"
        tyblue " 3. LTS版(长期支持版)       当前版本号：22.04"
        tyblue " 0. 不升级系统"
        tyblue "-------------------------注意事项-------------------------"
        yellow " 1.升级过程中遇到问话/对话框，如果不清楚，请选择yes/y/第一个选项"
        yellow " 2.升级系统可能需要15分钟或更久"
        yellow " 3.有的时候不能一次性更新到所选择的版本，可能要更新多次"
        yellow " 4.升级系统后以下配置可能会恢复系统默认配置："
        yellow "     ssh端口   ssh超时时间    bbr加速(恢复到关闭状态)"
        tyblue "----------------------------------------------------------"
        green  " 您现在的系统版本是：$systemVersion"
        tyblue "----------------------------------------------------------"
        echo
        choice=""
        while [[ ! "$choice" =~ ^(0|[1-9][0-9]*)$ ]] || ((choice>3))
        do
            read -p "您的选择是：" choice
        done
        if [[ $choice -ne 0 ]]; then
            if ! [[ "$(grep -i '^[ '$'\t]*port[ '$'\t]' /etc/ssh/sshd_config | awk '{print $2}')" =~ ^("22"|)$ ]]; then
                red "检测到ssh端口号被修改"
                red "升级系统后ssh端口号可能恢复默认值(22)"
                yellow "按回车键继续。。。"
                read -r -s -n 1 || true
            fi
            if [ $in_install_update_xray_tls_web -eq 1 ]; then
                echo
                tyblue "提示：即将开始升级系统"
                yellow " 升级完系统后服务器将重启，重启后，请再次运行脚本完成 Xray-TLS+Web 剩余部分的安装/升级"
                yellow " 再次运行脚本时，重复之前选过的选项即可"
                echo
                sleep 2s
                yellow "按回车键以继续。。。"
                read -r -s -n 1 || true
            fi
        fi
        local i
        for ((i=0;i<2;i++))
        do
            sed -i '/^[ \t]*Prompt[ \t]*=/d' /etc/update-manager/release-upgrades
            echo 'Prompt=normal' >> /etc/update-manager/release-upgrades
            case "$choice" in
                1)
                    do-release-upgrade -d -m server
                    do-release-upgrade -d -m server
                    sed -i 's/Prompt=normal/Prompt=lts/' /etc/update-manager/release-upgrades
                    do-release-upgrade -d -m server
                    do-release-upgrade -d -m server
                    sed -i 's/Prompt=lts/Prompt=normal/' /etc/update-manager/release-upgrades
                    do-release-upgrade -p -m server
                    do-release-upgrade -p -m server
                    sed -i 's/Prompt=normal/Prompt=lts/' /etc/update-manager/release-upgrades
                    do-release-upgrade -p -m server
                    do-release-upgrade -p -m server
                    ;;
                2)
                    do-release-upgrade -m server
                    do-release-upgrade -m server
                    ;;
                3)
                    sed -i 's/Prompt=normal/Prompt=lts/' /etc/update-manager/release-upgrades
                    do-release-upgrade -m server
                    do-release-upgrade -m server
                    ;;
            esac
            $apt -y --purge autoremove
            $apt update
            $apt -y --purge autoremove
            $apt -y --auto-remove --purge --no-install-recommends full-upgrade
            $apt -y --purge autoremove
            $apt clean
        done
    }
    while ((1))
    do
        echo -e "\\n\\n\\n"
        tyblue "-----------------------是否更新系统组件？-----------------------"
        green  " 1. 更新已安装软件，并升级系统 (Ubuntu专享)"
        green  " 2. 仅更新已安装软件"
        red    " 3. 不更新"
        if [[ "$release" == "ubuntu" ]] && (($(free -m | sed -n 2p | awk '{print $2}')<400)); then
            red "检测到内存过小，升级系统可能导致无法开机，请谨慎选择"
        fi
        echo
        choice=""
        while [ "$choice" != "1" ] && [ "$choice" != "2" ] && [ "$choice" != "3" ]
        do
            read -p "您的选择是：" choice
        done
        if [[ "$release" == "ubuntu" ]] || [[ $choice -ne 1 ]]; then
            break
        fi
        echo
        yellow " 更新系统仅支持Ubuntu！"
        sleep 3s
    done
    if [[ $choice -eq 1 ]]; then
        updateSystem
        $apt -y --purge autoremove
        $apt clean
    elif [[ $choice -eq 2 ]]; then
        tyblue "-----------------------即将开始更新-----------------------"
        yellow " 更新过程中遇到问话/对话框，如果不明白，选择yes/y/第一个选项"
        yellow " 按回车键继续。。。"
        read -r -s -n 1 || true
        $apt -y --purge autoremove
        $apt update
        $apt -y --purge autoremove
        $apt -y --auto-remove --purge --no-install-recommends full-upgrade
        $apt -y --purge autoremove
        $apt clean
        $dnf -y autoremove
        $dnf_no_install_recommends -y upgrade
        $dnf -y autoremove
        $dnf clean all
    fi
}

#安装bbr
install_bbr()
{
    #输出：latest_kernel_version 和 your_kernel_version
    get_kernel_info()
    {
        green "正在获取最新版本内核版本号。。。。(60内秒未获取成功自动跳过)"
        your_kernel_version="$(uname -r | cut -d - -f 1)"
        while [ ${your_kernel_version##*.} -eq 0 ]
        do
            your_kernel_version=${your_kernel_version%.*}
        done
        if ! timeout 60 wget -q -O "temp_kernel_version" "https://kernel.ubuntu.com/~kernel-ppa/mainline/"; then
            yellow "获取内核版本超时或失败，跳过内核检查"
            latest_kernel_version="error"
            rm -f temp_kernel_version 2>/dev/null
            return 0
        fi
        local kernel_list=()
        local kernel_list_temp
        kernel_list_temp=($(awk -F'\"v' '/v[0-9]/{print $2}' "temp_kernel_version" | cut -d '"' -f1 | cut -d '/' -f1 | sort -rV))
        if [ ${#kernel_list_temp[@]} -le 1 ]; then
            latest_kernel_version="error"
            return 1
        fi
        local i2=0
        local i3
        local kernel_rc=""
        local kernel_list_temp2
        while ((i2<${#kernel_list_temp[@]}))
        do
            if [[ "${kernel_list_temp[$i2]}" =~ -rc(0|[1-9][0-9]*)$ ]] && [ "$kernel_rc" == "" ]; then
                kernel_list_temp2=("${kernel_list_temp[$i2]}")
                kernel_rc="${kernel_list_temp[$i2]%-*}"
                i2=$((i2+1))
            elif [[ "${kernel_list_temp[$i2]}" =~ -rc(0|[1-9][0-9]*)$ ]] && [ "${kernel_list_temp[$i2]%-*}" == "$kernel_rc" ]; then
                kernel_list_temp2+=("${kernel_list_temp[$i2]}")
                i2=$((i2+1))
            elif [[ "${kernel_list_temp[$i2]}" =~ -rc(0|[1-9][0-9]*)$ ]] && [ "${kernel_list_temp[$i2]%-*}" != "$kernel_rc" ]; then
                for((i3=0;i3<${#kernel_list_temp2[@]};i3++))
                do
                    kernel_list+=("${kernel_list_temp2[$i3]}")
                done
                kernel_rc=""
            elif [ -z "$kernel_rc" ] || version_ge "${kernel_list_temp[$i2]}" "$kernel_rc"; then
                kernel_list+=("${kernel_list_temp[$i2]}")
                i2=$((i2+1))
            else
                for((i3=0;i3<${#kernel_list_temp2[@]};i3++))
                do
                    kernel_list+=("${kernel_list_temp2[$i3]}")
                done
                kernel_rc=""
            fi
        done
        if [ -n "$kernel_rc" ]; then
            for((i3=0;i3<${#kernel_list_temp2[@]};i3++))
            do
                kernel_list+=("${kernel_list_temp2[$i3]}")
            done
        fi
        latest_kernel_version="${kernel_list[0]}"
        if [[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]; then
            local rc_version
            rc_version="$(uname -r | cut -d - -f 2)"
            if [[ $rc_version =~ rc ]]; then
                rc_version="${rc_version##*'rc'}"
                your_kernel_version="${your_kernel_version}-rc${rc_version}"
            fi
            if uname -r | grep -q xanmod; then
                your_kernel_version="${your_kernel_version}-xanmod"
            fi
        else
            latest_kernel_version="${latest_kernel_version%%-*}"
        fi
    }
    #卸载多余内核
    remove_other_kernel()
    {
        local exit_code=1
        if [[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]; then
            dpkg --list > "temp_installed_list"
            local kernel_list_image
            kernel_list_image=($(awk '{print $2}' "temp_installed_list" | grep '^linux-image' || true))
            local kernel_list_modules
            kernel_list_modules=($(awk '{print $2}' "temp_installed_list" | grep '^linux-modules' || true))
            local kernel_now
            kernel_now="$(uname -r)"
            local ok_install=0
            for ((i=${#kernel_list_image[@]}-1;i>=0;i--))
            do
                if [[ "${kernel_list_image[$i]}" =~ "$kernel_now" ]]; then
                    unset 'kernel_list_image[$i]'
                    ((ok_install++)) || true
                fi
            done
            if [ $ok_install -lt 1 ]; then
                red "未发现正在使用的内核，可能已经被卸载，请先重新启动"
                yellow "按回车键继续。。。"
                read -r -s -n 1 || true
                return 1
            fi
            for ((i=${#kernel_list_modules[@]}-1;i>=0;i--))
            do
                if [[ "${kernel_list_modules[$i]}" =~ "$kernel_now" ]]; then
                    unset 'kernel_list_modules[$i]'
                fi
            done
            if [ ${#kernel_list_modules[@]} -eq 0 ] && [ ${#kernel_list_image[@]} -eq 0 ]; then
                yellow "没有内核可卸载"
                return 0
            fi
            apt_purge "${kernel_list_image[@]}" "${kernel_list_modules[@]}" && exit_code=0
            [ $exit_code -eq 1 ] && $apt_no_install_recommends -y -f install
            apt-mark manual "^grub"
        else
            rpm -qa > "temp_installed_list"
            local kernel_list
            kernel_list=($(grep -E '^kernel(|-ml|-lt)-[0-9]' "temp_installed_list" || true))
            #local kernel_list_headers
            #kernel_list_headers=($(grep -E '^kernel(|-ml|-lt)-headers' "temp_installed_list" || true))
            local kernel_list_devel
            kernel_list_devel=($(grep -E '^kernel(|-ml|-lt)-devel' "temp_installed_list" || true))
            local kernel_list_modules
            kernel_list_modules=($(grep -E '^kernel(|-ml|-lt)-modules' "temp_installed_list" || true))
            local kernel_list_core
            kernel_list_core=($(grep -E '^kernel(|-ml|-lt)-core' "temp_installed_list" || true))
            local kernel_now
            kernel_now="$(uname -r)"
            local ok_install=0
            for ((i=${#kernel_list[@]}-1;i>=0;i--))
            do
                if [[ "${kernel_list[$i]}" =~ "$kernel_now" ]]; then
                    unset 'kernel_list[$i]'
                    ((ok_install++)) || true
                fi
            done
            if [ $ok_install -lt 1 ]; then
                red "未发现正在使用的内核，可能已经被卸载，请先重新启动"
                yellow "按回车键继续。。。"
                read -r -s -n 1 || true
                return 1
            fi
            #for ((i=${#kernel_list_headers[@]}-1;i>=0;i--))
            #do
            #    if [[ "${kernel_list_headers[$i]}" =~ "$kernel_now" ]]; then
            #        unset 'kernel_list_headers[$i]'
            #    fi
            #done
            for ((i=${#kernel_list_devel[@]}-1;i>=0;i--))
            do
                if [[ "${kernel_list_devel[$i]}" =~ "$kernel_now" ]]; then
                    unset 'kernel_list_devel[$i]'
                fi
            done
            for ((i=${#kernel_list_modules[@]}-1;i>=0;i--))
            do
                if [[ "${kernel_list_modules[$i]}" =~ "$kernel_now" ]]; then
                    unset 'kernel_list_modules[$i]'
                fi
            done
            for ((i=${#kernel_list_core[@]}-1;i>=0;i--))
            do
                if [[ "${kernel_list_core[$i]}" =~ "$kernel_now" ]]; then
                    unset 'kernel_list_core[$i]'
                fi
            done
            #if [ ${#kernel_list[@]} -eq 0 ] && [ ${#kernel_list_headers[@]} -eq 0 ] && [ ${#kernel_list_devel[@]} -eq 0 ] && [ ${#kernel_list_modules[@]} -eq 0 ] && [ ${#kernel_list_core[@]} -eq 0 ]; then
            if [ ${#kernel_list[@]} -eq 0 ] && [ ${#kernel_list_devel[@]} -eq 0 ] && [ ${#kernel_list_modules[@]} -eq 0 ] && [ ${#kernel_list_core[@]} -eq 0 ]; then
                yellow "没有内核可卸载"
                return 0
            fi
            #$dnf -y remove "${kernel_list[@]}" "${kernel_list_headers[@]}" "${kernel_list_modules[@]}" "${kernel_list_core[@]}" "${kernel_list_devel[@]}" && exit_code=0
            $dnf -y remove "${kernel_list[@]}" "${kernel_list_modules[@]}" "${kernel_list_core[@]}" "${kernel_list_devel[@]}" && exit_code=0
        fi
        if [ $exit_code -eq 0 ]; then
            green "卸载成功"
        else
            red "卸载失败！"
            yellow "按回车键继续或Ctrl+c退出"
            read -r -s -n 1 || true
            return 1
        fi
    }
    change_qdisc()
    {
        local list=('fq' 'fq_pie' 'cake' 'fq_codel')
        tyblue "---------------请选择你要使用的队列算法---------------"
        green  " 1.fq"
        green  " 2.fq_pie"
        tyblue " 3.cake"
        tyblue " 4.fq_codel"
        choice=""
        while [[ ! "$choice" =~ ^([1-9][0-9]*)$ ]] || ((choice>4))
        do
            read -p "您的选择是：" choice
        done
        local qdisc="${list[$((choice-1))]}"
        local default_qdisc
        default_qdisc="$(sysctl net.core.default_qdisc | cut -d = -f 2 | awk '{print $1}')"
        sed -i '/^[ \t]*net.core.default_qdisc[ \t]*=/d' /etc/sysctl.conf
        echo "net.core.default_qdisc = $qdisc" >> /etc/sysctl.conf
        sysctl -p
        sleep 1s
        if [ "$(sysctl net.core.default_qdisc | cut -d = -f 2 | awk '{print $1}')" == "$qdisc" ]; then
            green "更换成功！"
        else
            red "更换失败，内核不支持"
            sed -i '/^[ \t]*net.core.default_qdisc[ \t]*=/d' /etc/sysctl.conf
            echo "net.core.default_qdisc = $default_qdisc" >> /etc/sysctl.conf
            return 1
        fi
    }
    enable_ecn()
    {
        if [[ ! -f /sys/module/tcp_bbr2/parameters/ecn_enable ]] || [ "$(sysctl net.ipv4.tcp_congestion_control | cut -d = -f 2 | awk '{print $1}')" != "bbr2" ]; then
            red "请先开启bbr2！"
            return 1
        fi
        if [ "$(cat /sys/module/tcp_bbr2/parameters/ecn_enable)" == "Y" ] && [ "$(sysctl net.ipv4.tcp_ecn | cut -d = -f 2 | awk '{print $1}')" == "1" ]; then
            green "bbr2_ECN 已启用！"
            tyblue "重启系统bbr2_ECN将自动关闭"
            return 0
        fi
        tyblue "提示：bbr2_ECN 会在系统重启后自动关闭"
        tyblue " 若重启系统，可以 运行脚本 -> 安装/更新bbr -> 启用bbr2_ECN 来重新启用bbr2_ECN"
        yellow "按回车键以继续。。。"
        read -r -s -n 1 || true
        echo Y > /sys/module/tcp_bbr2/parameters/ecn_enable
        sysctl net.ipv4.tcp_ecn=1
        sleep 1s
        if [ "$(cat /sys/module/tcp_bbr2/parameters/ecn_enable)" == "Y" ] && [ "$(sysctl net.ipv4.tcp_ecn | cut -d = -f 2 | awk '{print $1}')" == "1" ]; then
            green "bbr2_ECN 已启用"
            return 0
        else
            red "bbr2_ECN 启用失败"
            return 1
        fi
    }
    local your_kernel_version
    local latest_kernel_version
    get_kernel_info
    if ! grep -q "#This file has been edited by Xray-TLS-Web-setup-script" /etc/sysctl.conf; then
        echo >> /etc/sysctl.conf
        echo "#This file has been edited by Xray-TLS-Web-setup-script" >> /etc/sysctl.conf
    fi
    while :
    do
        echo -e "\\n\\n\\n"
        tyblue "------------------请选择要使用的bbr版本------------------"
        green  "  1. 安装/升级最新稳定版内核并启用bbr  (推荐)"
        green  "  2. 安装/升级最新xanmod内核并启用bbr  (推荐)"
        green  "  3. 安装/升级最新xanmod内核并启用bbr2 (推荐)"
        tyblue "  4. 安装/升级最新版内核并启用bbr"
        if version_ge $your_kernel_version 4.9; then
            tyblue "  5. 启用bbr"
        else
            tyblue "  5. 升级内核启用bbr"
        fi
        tyblue "  6. 启用bbr2"
        tyblue "  7. 安装第三方内核并启用bbrplus/bbr魔改版/暴力bbr魔改版/锐速"
        tyblue "  8. 更换队列算法"
        tyblue "  9. 开启/关闭bbr2_ECN"
        tyblue " 10. 卸载多余内核"
        tyblue "  0. 退出bbr安装"
        tyblue "------------------关于安装bbr加速的说明------------------"
        green  " bbr拥塞算法可以大幅提升网络速度，建议启用"
        yellow " 更换第三方内核可能造成系统不稳定，甚至无法开机"
        tyblue "---------------------------------------------------------"
        tyblue " 当前内核版本：${your_kernel_version}"
        tyblue " 最新内核版本：${latest_kernel_version}"
        tyblue " 当前内核是否支持bbr："
        if version_ge $your_kernel_version 4.9; then
            green "     是"
        else
            red "     否，需升级内核"
        fi
        tyblue "   当前拥塞控制算法："
        local tcp_congestion_control
        tcp_congestion_control=$(sysctl net.ipv4.tcp_congestion_control | cut -d = -f 2 | awk '{print $1}')
        if [[ "$tcp_congestion_control" =~ bbr|nanqinlang|tsunami ]]; then
            if [ $tcp_congestion_control == nanqinlang ]; then
                tcp_congestion_control="${tcp_congestion_control} \\033[35m(暴力bbr魔改版)"
            elif [ $tcp_congestion_control == tsunami ]; then
                tcp_congestion_control="${tcp_congestion_control} \\033[35m(bbr魔改版)"
            fi
            green  "       ${tcp_congestion_control}"
        else
            tyblue "       ${tcp_congestion_control} \\033[31m(bbr未启用)"
        fi
        tyblue "   当前队列算法："
        green "       $(sysctl net.core.default_qdisc | cut -d = -f 2 | awk '{print $1}')"
        tyblue "   当前bbr2_ECN："
        if [ "$(cat /sys/module/tcp_bbr2/parameters/ecn_enable 2>/dev/null)" == "Y" ] && [ "$(sysctl net.ipv4.tcp_ecn | cut -d = -f 2 | awk '{print $1}')" == "1" ]; then
            green  "       已启用"
        else
            blue   "       未启用"
        fi
        echo
        local choice=""
        while [[ ! "$choice" =~ ^(0|[1-9][0-9]*)$ ]] || ((choice>10))
        do
            read -p "您的选择是：" choice
        done
        if (( 1<=choice&&choice<=4 )); then
            if (( choice==1 || choice==4 )) && ([[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]) && ! dpkg-deb --help | grep -qw "zstd"; then
                red    "当前系统dpkg不支持解压zst包，不支持安装此内核！"
                green  "请更新系统，或选择使用其他系统，或选择安装xanmod内核"
            elif (( choice==2 || choice==3 )) && ([ $release == "centos" ] || [[ "$release" == "centos-stream" ]] || [[ "$release" == "oracle" ]] || [ $release == "rhel" ] || [ $release == "fedora" ] || [ $release == "other-redhat" ]); then
                red "xanmod内核仅支持Debian系的系统，如Ubuntu、Debian、deepin、UOS"
            else
                if (( choice==1 || choice==4 )) && ([[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]); then
                    check_important_dependence_installed "linux-base" ""
                    if ! version_ge "$(dpkg --list | grep '^[ '$'\t]*ii[ '$'\t][ '$'\t]*linux-base[ '$'\t]' | awk '{print $3}')" "4.5ubuntu1~16.04.1"; then
                        install_dependence linux-base
                        if ! version_ge "$(dpkg --list | grep '^[ '$'\t]*ii[ '$'\t][ '$'\t]*linux-base[ '$'\t]' | awk '{print $3}')" "4.5ubuntu1~16.04.1"; then
                            if ! $apt update; then
                                red "$apt update出错"
                                green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
                                yellow "按回车键继续或者Ctrl+c退出"
                                read -r -s -n 1 || true
                            fi
                            install_dependence linux-base
                        fi
                    fi
                fi
                if (( choice==1 || choice==4 )) && ([[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]) && ! version_ge "$(dpkg --list | grep '^[ '$'\t]*ii[ '$'\t][ '$'\t]*linux-base[ '$'\t]' | awk '{print $3}')" "4.5ubuntu1~16.04.1"; then
                    red    "当前系统版本过低，不支持安装此内核！"
                    green  "请使用新系统或选择安装xanmod内核"
                else
                    if [[ $choice -eq 3 ]]; then
                        local temp_bbr=bbr2
                    else
                        local temp_bbr=bbr
                    fi
                    if ! ([ "$(sysctl net.ipv4.tcp_congestion_control | cut -d = -f 2 | awk '{print $1}')" == "$temp_bbr" ] && [ "$(grep '^[ '$'\t]*net.ipv4.tcp_congestion_control[ '$'\t]*=' "/etc/sysctl.conf" | tail -n 1 | cut -d = -f 2 | awk '{print $1}')" == "$temp_bbr" ] && [ "$(sysctl net.core.default_qdisc | cut -d = -f 2 | awk '{print $1}')" == "$(grep '^[ '$'\t]*net.core.default_qdisc[ '$'\t]*=' "/etc/sysctl.conf" | tail -n 1 | cut -d = -f 2 | awk '{print $1}')" ]); then
                        sed -i '/^[ \t]*net.core.default_qdisc[ \t]*=/d' /etc/sysctl.conf
                        sed -i '/^[ \t]*net.ipv4.tcp_congestion_control[ \t]*=/d' /etc/sysctl.conf
                        echo 'net.core.default_qdisc = fq' >> /etc/sysctl.conf
                        echo "net.ipv4.tcp_congestion_control = $temp_bbr" >> /etc/sysctl.conf
                        sysctl -p
                    fi
                    if [ $in_install_update_xray_tls_web -eq 1 ]; then
                        echo
                        tyblue "提示："
                        yellow " 更换内核后服务器将重启，重启后，请再次运行脚本完成 Xray-TLS+Web 剩余部分的安装/升级"
                        yellow " 再次运行脚本时，重复之前选过的选项即可"
                        echo
                        sleep 2s
                        yellow "按回车键以继续。。。"
                        read -r -s -n 1 || true
                    fi
                    local temp_kernel_sh_url
                    if [[ $choice -eq 1 ]]; then
                        temp_kernel_sh_url="https://github.com/ywm/update-kernel/raw/master/update-kernel-stable.sh"
                    elif [[ $choice -eq 4 ]]; then
                        temp_kernel_sh_url="https://github.com/ywm/update-kernel/raw/master/update-kernel.sh"
                    else
                        temp_kernel_sh_url="https://github.com/ywm/xanmod-install/raw/main/xanmod-install.sh"
                    fi
                    if ! wget -O xanmod-install.sh "$temp_kernel_sh_url"; then
                        red    "获取内核安装脚本失败"
                        yellow "按回车键继续或者按Ctrl+c终止"
                        read -r -s -n 1 || true
                    fi
                    chmod +x xanmod-install.sh
                    ./xanmod-install.sh
                    if [ "$(sysctl net.ipv4.tcp_congestion_control | cut -d = -f 2 | awk '{print $1}')" == "$temp_bbr" ] && [ "$(sysctl net.core.default_qdisc | cut -d = -f 2 | awk '{print $1}')" == "$(grep '^[ '$'\t]*net.core.default_qdisc[ '$'\t]*=' "/etc/sysctl.conf" | tail -n 1 | cut -d = -f 2 | awk '{print $1}')" ]; then
                        green "--------------------$temp_bbr已安装--------------------"
                    else
                        red "开启$temp_bbr失败"
                        red "如果刚安装完内核，请先重启"
                        red "如果重启仍然无效，请尝试选项3"
                    fi
                fi
            fi
        elif [[ $choice -eq 5 ]]; then
            if [ "$(sysctl net.ipv4.tcp_congestion_control | cut -d = -f 2 | awk '{print $1}')" == "bbr" ] && [ "$(grep '^[ '$'\t]*net.ipv4.tcp_congestion_control[ '$'\t]*=' "/etc/sysctl.conf" | tail -n 1 | cut -d = -f 2 | awk '{print $1}')" == "bbr" ] && [ "$(sysctl net.core.default_qdisc | cut -d = -f 2 | awk '{print $1}')" == "$(grep '^[ '$'\t]*net.core.default_qdisc[ '$'\t]*=' "/etc/sysctl.conf" | tail -n 1 | cut -d = -f 2 | awk '{print $1}')" ]; then
                green "--------------------bbr已安装--------------------"
            else
                sed -i '/^[ \t]*net.core.default_qdisc[ \t]*=/d' /etc/sysctl.conf
                sed -i '/^[ \t]*net.ipv4.tcp_congestion_control[ \t]*=/d' /etc/sysctl.conf
                echo 'net.core.default_qdisc = fq' >> /etc/sysctl.conf
                echo 'net.ipv4.tcp_congestion_control = bbr' >> /etc/sysctl.conf
                sysctl -p
                sleep 1s
                if [ "$(sysctl net.ipv4.tcp_congestion_control | cut -d = -f 2 | awk '{print $1}')" == "bbr" ] && [ "$(sysctl net.core.default_qdisc | cut -d = -f 2 | awk '{print $1}')" == "fq" ]; then
                    green "--------------------bbr已安装--------------------"
                else
                    if [ $in_install_update_xray_tls_web -eq 1 ]; then
                        echo
                        tyblue "提示：开启bbr需要更换内核"
                        yellow " 更换内核后服务器将重启，重启后，请再次运行脚本完成 Xray-TLS+Web 剩余部分的安装/升级"
                        yellow " 再次运行脚本时，重复之前选过的选项即可"
                        echo
                        sleep 2s
                        yellow "按回车键以继续。。。"
                        read -r -s -n 1 || true
                    fi
                    if ! wget -O bbr.sh https://github.com/teddysun/across/raw/master/bbr.sh; then
                        red    "获取bbr脚本失败"
                        yellow "按回车键继续或者按Ctrl+c终止"
                        read -r -s -n 1 || true
                    fi
                    chmod +x bbr.sh
                    ./bbr.sh
                fi
            fi
        elif [[ $choice -eq 6 ]]; then
            if [ "$(sysctl net.ipv4.tcp_congestion_control | cut -d = -f 2 | awk '{print $1}')" == "bbr2" ] && [ "$(grep '^[ '$'\t]*net.ipv4.tcp_congestion_control[ '$'\t]*=' "/etc/sysctl.conf" | tail -n 1 | cut -d = -f 2 | awk '{print $1}')" == "bbr2" ] && [ "$(sysctl net.core.default_qdisc | cut -d = -f 2 | awk '{print $1}')" == "$(grep '^[ '$'\t]*net.core.default_qdisc[ '$'\t]*=' "/etc/sysctl.conf" | tail -n 1 | cut -d = -f 2 | awk '{print $1}')" ]; then
                green "--------------------bbr2已安装--------------------"
            else
                sed -i '/^[ \t]*net.core.default_qdisc[ \t]*=/d' /etc/sysctl.conf
                sed -i '/^[ \t]*net.ipv4.tcp_congestion_control[ \t]*=/d' /etc/sysctl.conf
                echo 'net.core.default_qdisc = fq' >> /etc/sysctl.conf
                echo 'net.ipv4.tcp_congestion_control = bbr2' >> /etc/sysctl.conf
                sysctl -p
                sleep 1s
                if [ "$(sysctl net.ipv4.tcp_congestion_control | cut -d = -f 2 | awk '{print $1}')" == "bbr2" ] && [ "$(sysctl net.core.default_qdisc | cut -d = -f 2 | awk '{print $1}')" == "fq" ]; then
                    green "--------------------bbr2已安装--------------------"
                else
                    red "启用bbr2失败"
                    yellow "可能是内核不支持"
                fi
            fi
        elif [[ $choice -eq 7 ]]; then
            tyblue "提示：安装bbrplus/bbr魔改版/暴力bbr魔改版/锐速内核需要重启"
            if [ $in_install_update_xray_tls_web -eq 1 ]; then
                yellow " 重启后，请："
                yellow "    1. 再次运行脚本，重复之前选过的选项"
                yellow "    2. 到这一步时，再次选择这个选项完成 bbrplus/bbr魔改版/暴力bbr魔改版/锐速 剩余部分的安装"
                yellow "    3. 选择 \"退出bbr安装\" 选项完成 Xray-TLS+Web 剩余部分的安装/升级"
            else
                yellow " 重启后，请再次运行脚本并选择这个选项完成 bbrplus/bbr魔改版/暴力bbr魔改版/锐速 剩余部分的安装"
            fi
            sleep 2s
            yellow " 按回车键以继续。。。。"
            read -r -s -n 1 || true
            if ! wget -O tcp.sh "https://raw.githubusercontent.com/chiakge/Linux-NetSpeed/master/tcp.sh"; then
                red    "获取脚本失败"
                yellow "按回车键继续或者按Ctrl+c终止"
                read -r -s -n 1 || true
            fi
            chmod +x tcp.sh
            ./tcp.sh
        elif [[ $choice -eq 8 ]]; then
            change_qdisc
        elif [[ $choice -eq 9 ]]; then
            enable_ecn
        elif [[ $choice -eq 10 ]]; then
            tyblue " 该操作将会卸载除现在正在使用的内核外的其余内核"
            tyblue "    您正在使用的内核是：$(uname -r)"
            ask_if "是否继续？[y/n]" && remove_other_kernel
        else
            break
        fi
        sleep 3s
    done
}


#读取伪装类型 输入domain 输出pretend
readPretend()
{
    local queren=0
    while [ $queren -ne 1 ]
    do
        echo -e "\\n\\n\\n"
        tyblue "------------------------------请选择伪装网站页面------------------------------"
        green  " 1. Cloudreve (推荐)"
        purple "     个人网盘"
        green  " 2. Nextcloud (推荐)"
        purple "     个人网盘，需安装php"
        tyblue " 3. 403页面"
        purple "     模拟网站后台"
        red    " 4. 自定义静态网站 (不推荐)"
        red    " 5. 自定义反向代理网页 (不推荐)"
        echo
        green  " 内存<128MB 建议选择 403页面"
        green  " 128MB<=内存<1G 建议选择 Cloudreve"
        green  " 内存>=1G 建议选择 Nextcloud 或 Cloudreve"
        echo
        yellow " 关于选择伪装网站的详细说明见：https://github.com/ywm/Xray-script#伪装网站说明"
        echo
        pretend=""
        while [[ "$pretend" != "1" && "$pretend" != "2" && "$pretend" != "3" && "$pretend" != "4" && "$pretend" != "5" ]]
        do
            read -p "您的选择是：" pretend
        done
        queren=1
        if [ $pretend -eq 1 ]; then
            if [ -z "$machine" ]; then
                red "您的VPS指令集不支持Cloudreve！"
                yellow "Cloudreve仅支持 x86_64, arm64, armv7, armv6, armv5 !"
                sleep 3s
                queren=0
            fi
        elif [ $pretend -eq 2 ]; then
            if (([ $release == "centos" ] || [[ "$release" == "centos-stream" ]] || [[ "$release" == "oracle" ]]) && ! version_ge "$systemVersion" "8" ) || ([ $release == "rhel" ] && ! version_ge "$systemVersion" "8") || ([ $release == "fedora" ] && ! version_ge "$systemVersion" "30") || ([[ "$release" == "ubuntu" ]] && ! version_ge "$systemVersion" "20.04") || ([[ "$release" == "debian" ]] && ! version_ge "$systemVersion" "11"); then
                red "系统版本过低，无法安装php！"
                echo
                tyblue "安装Nextcloud需要安装php"
                yellow "仅支持在以下版本系统下安装php："
                yellow " 1. Ubuntu 20.04+"
                yellow " 2. Debian 11+"
                yellow " 3. 其他以 Debian 11+ 为基的系统"
                yellow " 4. Red Hat Enterprise Linux 8+"
                yellow " 5. CentOS 8+"
                yellow " 6. Fedora 30+"
                yellow " 7. Oracle Linux 8+"
                yellow " 8. 其他以 Red Hat 8+ 为基的系统"
                sleep 3s
                queren=0
                continue
            elif [[ "$release" == "other-debian" ]] || [ $release == "other-redhat" ]; then
                yellow "未知的系统，可能导致php安装失败！"
                echo
                tyblue "安装Nextcloud需要安装php"
                yellow "仅支持在以下版本系统下安装php："
                yellow " 1. Ubuntu 20.04+"
                yellow " 2. Debian 11+"
                yellow " 3. 其他以 Debian 11+ 为基的系统"
                yellow " 4. Red Hat Enterprise Linux 8+"
                yellow " 5. CentOS 8+"
                yellow " 6. Fedora 30+"
                yellow " 7. Oracle Linux 8+"
                yellow " 8. 其他以 Red Hat 8+ 为基的系统"
                ask_if "确定选择吗？[y/n]" || { queren=0 && continue; }
            elif [ $release == "deepin" ]; then
                red "php暂不支持deepin，请更换其他系统"
                sleep 3s
                queren=0
                continue
            fi
            if [[ $php_is_installed -eq 0 ]]; then
                tyblue "安装Nextcloud需要安装php"
                yellow "编译&&安装php可能需要额外消耗15-60分钟"
                yellow "php将占用一定系统资源，不建议内存<512M的机器使用"
                ask_if "确定选择吗？[y/n]" || queren=0
            fi
        elif [ $pretend -eq 4 ]; then
            tyblue "安装完成后请在 \"${nginx_prefix}/html/$1\" 放置您的网站源代码"
            ask_if "确认并继续？[y/n]" || queren=0
        elif [ $pretend -eq 5 ]; then
            yellow "输入反向代理网址，格式如：\"https://v.qq.com\""
            pretend=""
            while [ -z "$pretend" ]
            do
                read -p "请输入反向代理网址：" pretend
            done
        fi
    done
}


readDomain()
{
    check_domain()
    {
        if [ -z "${1:-}" ]; then
            return 1
        elif [ "${1%%.*}" == "www" ]; then
            red "域名前面不要带www!"
            return 1
        elif [ "$(echo -n "$1" | wc -c)" -gt 42 ]; then
            red "域名过长!"
            return 1
        else
            return 0
        fi
    }
    
    local main_domain=""
    local pretend
    
    echo -e "\n\n\n"
    tyblue "--------------------域名配置--------------------"
    
    # 读取主域名
    local queren=0
    while [ $queren -ne 1 ]
    do
        main_domain=""
        echo
        tyblue '请输入主域名(例如: example.com)'
        while ! check_domain "$main_domain"
        do
            read -p "请输入域名:" main_domain
        done
        echo
        ask_if "您输入的域名是\"$main_domain\",确认吗?[y/n]" && queren=1
    done
    
    echo -e "\n\n"
    tyblue "--------------------子域名配置--------------------"
    tyblue "为了更好的隐蔽性,建议使用看起来正常的子域名前缀"
    echo
    yellow "常见业务子域名示例:"
    purple "  api, static, cdn, img, video, media, assets, file, data"
    echo
    
    # ===== REALITY 子域名 =====
    local reality_subdomain=""
    echo
    green  "┏━━ REALITY 协议 (直连,推荐日常使用) ━━┓"
    
    # 读取配置文件中的上次选择
    local last_reality_prefix=""
    if [ -f "$nginx_config" ]; then
        last_reality_prefix=$(grep "^#subdomain_prefix_list=" "$nginx_config" 2>/dev/null | cut -d= -f2 | awk '{print $1}' || true)
    fi
    
    if [ -n "$last_reality_prefix" ]; then
        tyblue "上次选择: ${last_reality_prefix:-主域名}"
        tyblue "直接回车使用上次配置,或输入新选择"
    else
        tyblue "推荐: api, data, portal"
    fi
    echo
    tyblue "  1. api      - API接口服务 (推荐)"
    tyblue "  2. data     - 数据服务"
    tyblue "  3. portal   - 门户服务"
    tyblue "  4. 自定义"
    tyblue "  5. 使用主域名"
    echo
    
    local choice=""
    read -p "您的选择 [直接回车使用上次配置]: " choice
    
    # 如果直接回车且有上次配置
    if [ -z "$choice" ] && [ -n "$last_reality_prefix" ]; then
        reality_subdomain="$last_reality_prefix"
        green "使用上次配置: ${reality_subdomain:-主域名}"
    else
        case $choice in
            1) reality_subdomain="api" ;;
            2) reality_subdomain="data" ;;
            3) reality_subdomain="portal" ;;
            4) read -p "请输入自定义前缀: " reality_subdomain ;;
            5) reality_subdomain="" ;;
            "") reality_subdomain="" ;;  # 没有上次配置时的默认选择
            *) 
                red "无效选择,使用主域名"
                reality_subdomain=""
                ;;
        esac
    fi
    
    local reality_domain
    [ -z "$reality_subdomain" ] && reality_domain="$main_domain" || reality_domain="${reality_subdomain}.${main_domain}"
    
    # ===== Trojan 子域名 =====
    local trojan_subdomain=""
    echo
    green  "┏━━ Trojan 协议 (传统协议,支持CDN) ━━┓"
    
    local last_trojan_prefix=""
    if [ -f "$nginx_config" ]; then
        last_trojan_prefix=$(grep "^#subdomain_prefix_list=" "$nginx_config" 2>/dev/null | cut -d= -f2 | awk '{print $2}' || true)
    fi
    
    if [ -n "$last_trojan_prefix" ]; then
        tyblue "上次选择: ${last_trojan_prefix:-主域名}"
        tyblue "直接回车使用上次配置,或输入新选择"
    else
        tyblue "推荐: static, media, file"
    fi
    echo
    tyblue "  1. static   - 静态资源 (推荐)"
    tyblue "  2. media    - 媒体服务"
    tyblue "  3. file     - 文件服务"
    tyblue "  4. 自定义"
    tyblue "  5. 使用主域名"
    echo
    choice=""
    read -p "您的选择 [直接回车使用上次配置]: " choice
    
    if [ -z "$choice" ] && [ -n "$last_trojan_prefix" ]; then
        trojan_subdomain="$last_trojan_prefix"
        green "使用上次配置: ${trojan_subdomain:-主域名}"
    else
        case $choice in
            1) trojan_subdomain="static" ;;
            2) trojan_subdomain="media" ;;
            3) trojan_subdomain="file" ;;
            4) read -p "请输入自定义前缀: " trojan_subdomain ;;
            5) trojan_subdomain="" ;;
            "") trojan_subdomain="" ;;
            *)
                red "无效选择,使用主域名"
                trojan_subdomain=""
                ;;
        esac
    fi
    
    local trojan_domain
    [ -z "$trojan_subdomain" ] && trojan_domain="$main_domain" || trojan_domain="${trojan_subdomain}.${main_domain}"
    
    # ===== XHTTP 子域名 =====
    local xhttp_subdomain=""
    echo
    green  "┏━━ XHTTP 协议 (支持CDN,可隐藏IP) ━━┓"
    
    local last_xhttp_prefix=""
    if [ -f "$nginx_config" ]; then
        last_xhttp_prefix=$(grep "^#subdomain_prefix_list=" "$nginx_config" 2>/dev/null | cut -d= -f2 | awk '{print $3}' || true)
    fi
    
    if [ -n "$last_xhttp_prefix" ]; then
        tyblue "上次选择: ${last_xhttp_prefix:-主域名}"
        tyblue "直接回车使用上次配置,或输入新选择"
    else
        tyblue "推荐: cdn, img, assets"
    fi
    echo
    tyblue "  1. cdn      - CDN加速 (推荐)"
    tyblue "  2. img      - 图片服务"
    tyblue "  3. assets   - 资源服务"
    tyblue "  4. 自定义"
    tyblue "  5. 使用主域名"
    echo
    choice=""
    read -p "您的选择 [直接回车使用上次配置]: " choice
    
    if [ -z "$choice" ] && [ -n "$last_xhttp_prefix" ]; then
        xhttp_subdomain="$last_xhttp_prefix"
        green "使用上次配置: ${xhttp_subdomain:-主域名}"
    else
        case $choice in
            1) xhttp_subdomain="cdn" ;;
            2) xhttp_subdomain="img" ;;
            3) xhttp_subdomain="assets" ;;
            4) read -p "请输入自定义前缀: " xhttp_subdomain ;;
            5) xhttp_subdomain="" ;;
            "") xhttp_subdomain="" ;;
            *)
                red "无效选择,使用主域名"
                xhttp_subdomain=""
                ;;
        esac
    fi
    
    local xhttp_domain
    [ -z "$xhttp_subdomain" ] && xhttp_domain="$main_domain" || xhttp_domain="${xhttp_subdomain}.${main_domain}"
    
    # ===== XHTTP IPv6 下行域名配置 =====
    echo
    tyblue "--------------------XHTTP IPv6 下行配置--------------------"
    yellow "XHTTP 支持上下行分离模式:"
    purple "  • 上行: 走当前服务器 (低延迟)"
    purple "  • 下行: 走 IPv6 优选节点 (高带宽)"
    echo
    tyblue "请输入 IPv6 下行域名 (留空则使用 Cloudflare IPv6)"
    tyblue "注意: 此域名只需要 IPv6 解析 (AAAA 记录)"
    echo
    purple "常用公共 IPv6 节点示例:"
    purple "  • ipv6.cloudflare.com"
    echo
    
    local ipv6_domain=""
    read -p "IPv6 下行域名 [留空使用默认]: " ipv6_domain
    
    if [ -z "$ipv6_domain" ]; then
        ipv6_domain="ipv6.cloudflare.com"
        green "使用默认: Cloudflare IPv6 (${ipv6_domain})"
    else
        green "已设置 IPv6 下行: ${ipv6_domain}"
        yellow "请确保此域名有 AAAA 记录解析"
    fi
    
    # ===== XHTTP 优选域名/IP (伪装域名) 配置 =====
    echo
    tyblue "--------------------XHTTP 优选配置--------------------"
    yellow "是否为 XHTTP 启用优选域名/IP（常用于过 Cloudflare CDN 提速）？"
    echo
    local last_xhttp_cdn_domain=""
    if [ -f "$nginx_config" ]; then
        last_xhttp_cdn_domain=$(grep "^#xhttp_cdn_domain=" "$nginx_config" 2>/dev/null | cut -d= -f2 || true)
    fi
    if [ -n "$last_xhttp_cdn_domain" ]; then
        tyblue "上次选择: ${last_xhttp_cdn_domain}"
        tyblue "直接回车使用上次配置,或输入新选择"
    else
        purple "提示: 留空则默认不启用（即直连模式，使用真实域名）"
        purple "常见推荐: cf.dyn.riotcdn.net.cdn.cloudflare.net"
    fi
    echo
    
    local xhttp_cdn_domain_input=""
    if [ -n "$last_xhttp_cdn_domain" ]; then
        read -p "请输入优选域名/IP [直接回车使用上次配置]: " xhttp_cdn_domain_input
    else
        read -p "请输入优选域名/IP [直接回车跳过，不启用]: " xhttp_cdn_domain_input
    fi
    
    if [ -z "$xhttp_cdn_domain_input" ] && [ -n "$last_xhttp_cdn_domain" ]; then
        xhttp_cdn_domain="$last_xhttp_cdn_domain"
        green "使用上次配置: $xhttp_cdn_domain"
    elif [ -z "$xhttp_cdn_domain_input" ]; then
        xhttp_cdn_domain=""
        green "默认模式: 不启用优选域名（直连，使用真实域名 $xhttp_domain）"
    else
        xhttp_cdn_domain="$xhttp_cdn_domain_input"
        green "已设置优选域名/IP: $xhttp_cdn_domain"
    fi
    
    # 保存 IPv6 域名供后续使用
    ipv6_download_domain="$ipv6_domain"
    
    # ===== 显示配置预览 =====
    echo
    green  "━━━━━━━━━━ 域名配置预览 ━━━━━━━━━━"
    green  "  主域名:  $main_domain"
    green  "  REALITY: $reality_domain"
    green  "  Trojan:  $trojan_domain"
    green  "  XHTTP:   $xhttp_domain"
    if [ -n "${xhttp_cdn_domain:-}" ]; then
        purple "  CDN优选: $xhttp_cdn_domain"
    fi
    purple "  IPv6下行: $ipv6_domain"
    green  "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo
    
    if ! ask_if "确认配置?[y/n]"; then
        readDomain
        return
    fi
    
    # 存储域名配置
    domain_list=("$reality_domain" "$trojan_domain" "$xhttp_domain")
    true_domain_list=("$main_domain" "$main_domain" "$main_domain")
    
    # domain_config_list: 1=主域名, 2=子域名
    local reality_config=1
    local trojan_config=1
    local xhttp_config=1
    [ -n "$reality_subdomain" ] && reality_config=2
    [ -n "$trojan_subdomain" ] && trojan_config=2
    [ -n "$xhttp_subdomain" ] && xhttp_config=2
    
    domain_config_list=($reality_config $trojan_config $xhttp_config)
    subdomain_prefix_list=("$reality_subdomain" "$trojan_subdomain" "$xhttp_subdomain")
    
    # 选择伪装网站类型
    readPretend "$main_domain"
    pretend_list=("$pretend")
}


install_nginx_compile_toolchains()
{
    green "正在安装Nginx编译工具链。。。"
    if [ $release == "centos" ] || [[ "$release" == "centos-stream" ]] || [[ "$release" == "oracle" ]] || [ $release == "rhel" ] || [ $release == "fedora" ] || [ $release == "other-redhat" ]; then
        install_dependence ca-certificates wget gcc gcc-c++ make perl-IPC-Cmd perl-Getopt-Long perl-Data-Dumper
        if ! perl -e "use FindBin" > /dev/null 2>&1; then
            install_dependence perl-FindBin
        fi
    else
        install_dependence ca-certificates wget gcc g++ make perl-base perl
    fi
}
install_php_compile_toolchains()
{
    green "正在安装php编译工具链。。。"
    if [ $release == "centos" ] || [[ "$release" == "centos-stream" ]] || [[ "$release" == "oracle" ]] || [ $release == "rhel" ] || [ $release == "fedora" ] || [ $release == "other-redhat" ]; then
        install_dependence ca-certificates wget xz gcc gcc-c++ make pkgconf-pkg-config autoconf git
    else
        install_dependence ca-certificates wget xz-utils gcc g++ make pkg-config autoconf git
    fi
}
install_nginx_dependence()
{
    green "正在安装Nginx依赖。。。"
    if [ $release == "centos" ] || [[ "$release" == "centos-stream" ]] || [[ "$release" == "oracle" ]] || [ $release == "rhel" ] || [ $release == "fedora" ] || [ $release == "other-redhat" ]; then
        install_dependence pcre2-devel zlib-devel libxml2-devel libxslt-devel gd-devel geoip-devel libmaxminddb-devel perl-ExtUtils-Embed gperftools-devel perl-devel
    else
        install_dependence libpcre2-dev zlib1g-dev libxml2-dev libxslt1-dev libgd-dev libgeoip-dev libmaxminddb-dev libgoogle-perftools-dev libperl-dev
    fi
}
install_php_dependence()
{
    green "正在安装php依赖。。。"
    if [ $release == "centos" ] || [[ "$release" == "centos-stream" ]] || [[ "$release" == "oracle" ]] || [ $release == "rhel" ] || [ $release == "fedora" ] || [ $release == "other-redhat" ]; then
        fedora_install_remi
        install_dependence libxml2-devel sqlite-devel systemd-devel libacl-devel openssl-devel krb5-devel pcre2-devel zlib-devel bzip2-devel libcurl-devel gdbm-devel libdb-devel tokyocabinet-devel lmdb-devel enchant-devel libffi-devel libpng-devel gd-devel libwebp-devel libjpeg-turbo-devel libXpm-devel freetype-devel gmp-devel uw-imap-devel libicu-devel openldap-devel oniguruma-devel unixODBC-devel freetds-devel libpq-devel aspell-devel libedit-devel net-snmp-devel libsodium-devel libargon2-devel libtidy-devel libxslt-devel libzip-devel ImageMagick-devel
    else
        if ! $apt_no_install_recommends -y install libxml2-dev libsqlite3-dev libsystemd-dev libacl1-dev libapparmor-dev libssl-dev libkrb5-dev libpcre2-dev zlib1g-dev libbz2-dev libcurl4-openssl-dev libqdbm-dev libdb-dev libtokyocabinet-dev liblmdb-dev libenchant-2-dev libffi-dev libpng-dev libgd-dev libwebp-dev libjpeg-dev libxpm-dev libfreetype6-dev libgmp-dev libc-client2007e-dev libicu-dev libldap2-dev libsasl2-dev libonig-dev unixodbc-dev freetds-dev libpq-dev libpspell-dev libedit-dev libmm-dev libsnmp-dev libsodium-dev libargon2-dev libtidy-dev libxslt1-dev libzip-dev libmagickwand-dev && ! $apt_no_install_recommends -y install libxml2-dev libsqlite3-dev libsystemd-dev libacl1-dev libapparmor-dev libssl-dev libkrb5-dev libpcre2-dev zlib1g-dev libbz2-dev libcurl4-openssl-dev libqdbm-dev libdb-dev libtokyocabinet-dev liblmdb-dev libenchant-dev libffi-dev libpng-dev libgd-dev libwebp-dev libjpeg-dev libxpm-dev libfreetype6-dev libgmp-dev libc-client2007e-dev libicu-dev libldap2-dev libsasl2-dev libonig-dev unixodbc-dev freetds-dev libpq-dev libpspell-dev libedit-dev libmm-dev libsnmp-dev libsodium-dev libargon2-dev libtidy-dev libxslt1-dev libzip-dev libmagickwand-dev; then
            $apt update
            $apt_no_install_recommends -y -f install
            if ! $apt_no_install_recommends -y install libxml2-dev libsqlite3-dev libsystemd-dev libacl1-dev libapparmor-dev libssl-dev libkrb5-dev libpcre2-dev zlib1g-dev libbz2-dev libcurl4-openssl-dev libqdbm-dev libdb-dev libtokyocabinet-dev liblmdb-dev libenchant-2-dev libffi-dev libpng-dev libgd-dev libwebp-dev libjpeg-dev libxpm-dev libfreetype6-dev libgmp-dev libc-client2007e-dev libicu-dev libldap2-dev libsasl2-dev libonig-dev unixodbc-dev freetds-dev libpq-dev libpspell-dev libedit-dev libmm-dev libsnmp-dev libsodium-dev libargon2-dev libtidy-dev libxslt1-dev libzip-dev libmagickwand-dev && ! $apt_no_install_recommends -y install libxml2-dev libsqlite3-dev libsystemd-dev libacl1-dev libapparmor-dev libssl-dev libkrb5-dev libpcre2-dev zlib1g-dev libbz2-dev libcurl4-openssl-dev libqdbm-dev libdb-dev libtokyocabinet-dev liblmdb-dev libenchant-dev libffi-dev libpng-dev libgd-dev libwebp-dev libjpeg-dev libxpm-dev libfreetype6-dev libgmp-dev libc-client2007e-dev libicu-dev libldap2-dev libsasl2-dev libonig-dev unixodbc-dev freetds-dev libpq-dev libpspell-dev libedit-dev libmm-dev libsnmp-dev libsodium-dev libargon2-dev libtidy-dev libxslt1-dev libzip-dev libmagickwand-dev; then
                yellow "依赖安装失败！！"
                green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
                yellow "按回车键继续或者Ctrl+c退出"
                read -r -s -n 1 || true
            fi
        fi
    fi
}
install_acme_dependence()
{
    green "正在安装acme.sh依赖。。。"
    if [ $release == "centos" ] || [[ "$release" == "centos-stream" ]] || [[ "$release" == "oracle" ]] || [ $release == "rhel" ] || [ $release == "fedora" ] || [ $release == "other-redhat" ]; then
        install_dependence curl openssl crontabs
    else
        install_dependence curl openssl cron
    fi
}
install_web_dependence()
{
    green "正在安装伪装网站依赖。。。"
    if [ "${1:-}" == "" ]; then
        for i in ${pretend_list[@]:-}
        do
            if [ "$i" == "1" ]; then
                install_dependence ca-certificates wget
                break
            fi
        done
        for i in ${pretend_list[@]:-}
        do
            if [ "$i" == "2" ]; then
                install_dependence ca-certificates curl bzip2
                break
            fi
        done
    else
        if [ "$1" == "1" ]; then
            install_dependence ca-certificates wget
        elif [ "$1" == "2" ]; then
            install_dependence ca-certificates curl bzip2
        fi
    fi
}

#编译&&安装php
compile_php()
{
    green "正在编译php。。。。"
    local cflags
    local cxxflags
    gen_cflags
    gen_cxxflags
    if ! wget -O "${php_version}.tar.xz" "https://www.php.net/distributions/${php_version}.tar.xz"; then
        red    "获取php失败"
        yellow "按回车键继续或者按Ctrl+c终止"
        read -r -s -n 1 || true
    fi
    tar -xJf "${php_version}.tar.xz"
    rm -f "${php_version}.tar.xz"
    cd "${php_version}"
    #sed -i 's#db$THIS_VERSION/db_185.h include/db$THIS_VERSION/db_185.h include/db/db_185.h#& include/db_185.h#' configure
    if [[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]; then
        sed -i 's#if test -f $THIS_PREFIX/$PHP_LIBDIR/lib$LIB.a || test -f $THIS_PREFIX/$PHP_LIBDIR/lib$LIB.$SHLIB_SUFFIX_NAME#& || true#' configure
        sed -i 's#if test ! -r "$PDO_FREETDS_INSTALLATION_DIR/$PHP_LIBDIR/libsybdb.a" && test ! -r "$PDO_FREETDS_INSTALLATION_DIR/$PHP_LIBDIR/libsybdb.so"#& \&\& false#' configure
        ./configure --prefix=${php_prefix} --enable-embed=shared --enable-fpm --with-fpm-user=www-data --with-fpm-group=www-data --with-fpm-systemd --with-fpm-acl --with-fpm-apparmor --disable-phpdbg --with-layout=GNU --with-openssl --with-kerberos --with-external-pcre --with-zlib --enable-bcmath --with-bz2 --enable-calendar --with-curl --enable-dba --with-qdbm --with-db4 --with-tcadb --with-lmdb --with-enchant --enable-exif --with-ffi --enable-ftp --enable-gd --with-external-gd --with-avif --with-webp --with-jpeg --with-xpm --with-freetype --enable-gd-jis-conv --with-gettext --with-gmp --with-mhash --with-imap --with-imap-ssl --enable-intl --with-ldap --with-ldap-sasl --enable-mbstring --with-mysqli --with-mysql-sock --with-unixODBC --enable-pcntl --with-pdo-dblib --with-pdo-mysql --with-zlib-dir --with-pdo-odbc=unixODBC,/usr --with-pdo-pgsql --with-pgsql --with-pspell --with-libedit --with-mm --enable-shmop --with-snmp --enable-soap --enable-sockets --with-sodium --with-external-libcrypt --with-password-argon2 --enable-sysvmsg --enable-sysvsem --enable-sysvshm --with-tidy --with-xsl --with-zip --enable-mysqlnd --with-pear CFLAGS="${cflags[*]}" CXXFLAGS="${cxxflags[*]}"
    else
        ./configure --prefix=${php_prefix} --with-libdir=lib64 --enable-embed=shared --enable-fpm --with-fpm-user=www-data --with-fpm-group=www-data --with-fpm-systemd --with-fpm-acl --disable-phpdbg --with-layout=GNU --with-openssl --with-kerberos --with-external-pcre --with-zlib --enable-bcmath --with-bz2 --enable-calendar --with-curl --enable-dba --with-gdbm --with-db4 --with-tcadb --with-lmdb --with-enchant --enable-exif --with-ffi --enable-ftp --enable-gd --with-external-gd --with-avif --with-webp --with-jpeg --with-xpm --with-freetype --enable-gd-jis-conv --with-gettext --with-gmp --with-mhash --with-imap --with-imap-ssl --enable-intl --with-ldap --with-ldap-sasl --enable-mbstring --with-mysqli --with-mysql-sock --with-unixODBC --enable-pcntl --with-pdo-dblib --with-pdo-mysql --with-zlib-dir --with-pdo-odbc=unixODBC,/usr --with-pdo-pgsql --with-pgsql --with-pspell --with-libedit --enable-shmop --with-snmp --enable-soap --enable-sockets --with-sodium --with-external-libcrypt --with-password-argon2 --enable-sysvmsg --enable-sysvsem --enable-sysvshm --with-tidy --with-xsl --with-zip --enable-mysqlnd --with-pear CFLAGS="${cflags[*]}" CXXFLAGS="${cxxflags[*]}"
    fi
    swap_on 2048
    if ! make -j$cpu_thread_num; then
        swap_off
        red    "php编译失败！"
        green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
        yellow "在Bug修复前，建议使用Ubuntu最新版系统"
        exit 1
    fi
    swap_off
    cd ..
}
instal_php_imagick()
{
    local cflags
    gen_cflags
    if ! git clone https://github.com/Imagick/imagick; then
        yellow "获取php-imagick源码失败"
        yellow "按回车键继续或者按Ctrl+c终止"
        read -r -s -n 1 || true
    fi
    cd imagick
    ${php_prefix}/bin/phpize
    ./configure --with-php-config=${php_prefix}/bin/php-config CFLAGS="${cflags[*]}"
    swap_on 380
    if ! make -j$cpu_thread_num; then
        swap_off
        yellow "php-imagick编译失败"
        green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
        yellow "在Bug修复前，建议使用Ubuntu最新版系统"
        yellow "按回车键继续或者按Ctrl+c终止"
        read -r -s -n 1 || true
    else
        swap_off
    fi
    local imagick_extension_dir=""
    imagick_extension_dir="$(${php_prefix}/bin/php -i | grep "^extension_dir" | awk '{print $3}' || true)"
    if [ -n "$imagick_extension_dir" ] && [ -f modules/imagick.so ]; then
        mv modules/imagick.so "$imagick_extension_dir"
    else
        yellow "php-imagick 模块未安装（未找到扩展目录或编译产物）"
    fi
    cd ..
    rm -rf imagick
}
install_php_part1()
{
    green "正在安装php。。。。"
    cd "${php_version}"
    make install
    mv sapi/fpm/php-fpm.service "${php_prefix}/php-fpm.service.default.temp"
    mv php.ini-production "${php_prefix}"
    mv php.ini-development "${php_prefix}"
    cd ..
    rm -rf "${php_version}"
    instal_php_imagick
    mv "${php_prefix}/php-fpm.service.default.temp" "${php_prefix}/php-fpm.service.default"
    php_is_installed=1
}
install_php_part2()
{
    id www-data &>/dev/null || useradd -r -s /bin/bash www-data
    cp ${php_prefix}/etc/php-fpm.conf.default ${php_prefix}/etc/php-fpm.conf
    cp ${php_prefix}/etc/php-fpm.d/www.conf.default ${php_prefix}/etc/php-fpm.d/www.conf
    sed -i 's/^[ \t]*listen[ \t]*=/;&/g' ${php_prefix}/etc/php-fpm.d/www.conf
    sed -i 's/^[ \t]*env\[PATH\][ \t]*=/;&/g' ${php_prefix}/etc/php-fpm.d/www.conf
cat >> ${php_prefix}/etc/php-fpm.d/www.conf << EOF

listen = /dev/shm/php-fpm/php-fpm.sock
pm = dynamic
pm.max_children = $((16*cpu_thread_num))
pm.start_servers = $cpu_thread_num
pm.min_spare_servers = $cpu_thread_num
pm.max_spare_servers = $((16*cpu_thread_num))
env[PATH] = $PATH
EOF
    rm -rf "${php_prefix}/etc/php.ini"
    cp "${php_prefix}/php.ini-production" "${php_prefix}/etc/php.ini"
cat >> ${php_prefix}/etc/php.ini << EOF

[PHP]
extension=imagick.so
zend_extension=opcache.so
opcache.enable=1
date.timezone=$timezone

;如果使用mysql，并且使用unix domain socket方式连接，请正确设置以下内容
;pdo_mysql.default_socket=/var/run/mysqld/mysqld.sock
;mysqli.default_socket=/var/run/mysqld/mysqld.sock

memory_limit=-1
post_max_size=0
upload_max_filesize=9223372036854775807
max_file_uploads=50000
max_execution_time=0
max_input_time=0
output_buffering=4096
session.auto_start=0
EOF
    install -m 644 "${php_prefix}/php-fpm.service.default" $php_service
cat >> $php_service <<EOF

[Service]
ProtectSystem=false
ExecStartPre=/bin/rm -rf /dev/shm/php-fpm
ExecStartPre=/bin/mkdir /dev/shm/php-fpm
ExecStartPre=/bin/chmod 711 /dev/shm/php-fpm
ExecStartPre=/bin/chown www-data:www-data /dev/shm/php-fpm
ExecStopPost=/bin/rm -rf /dev/shm/php-fpm
EOF
    systemctl daemon-reload
}

#编译&&安装nignx
compile_nginx()
{
    green "正在编译Nginx。。。。"
    local cflags
    gen_cflags
    if ! wget -O ${nginx_version}.tar.gz https://nginx.org/download/${nginx_version}.tar.gz; then
        red    "获取nginx失败"
        yellow "按回车键继续或者按Ctrl+c终止"
        read -r -s -n 1 || true
    fi
    tar -zxf ${nginx_version}.tar.gz
    rm -f "${nginx_version}.tar.gz"
    if ! wget -O ${openssl_version}.tar.gz https://github.com/openssl/openssl/releases/download/${openssl_version}/${openssl_version}.tar.gz; then
        red    "获取openssl失败"
        yellow "按回车键继续或者按Ctrl+c终止"
        read -r -s -n 1 || true
    fi
    tar -zxf ${openssl_version}.tar.gz
    rm -f "${openssl_version}.tar.gz"

    # 下载 ngx_http_geoip2_module
    green "正在下载 ngx_http_geoip2_module..."
    if ! wget -O ngx_http_geoip2_module.zip "https://github.com/leev/ngx_http_geoip2_module/archive/refs/heads/master.zip"; then
        red    "获取 ngx_http_geoip2_module 失败"
        yellow "按回车键继续或者按Ctrl+c终止"
        read -r -s -n 1 || true
    fi
    unzip -q ngx_http_geoip2_module.zip
    rm -f ngx_http_geoip2_module.zip

    cd ${nginx_version}
    
    openssl_supports_quic=0
    if version_ge "${openssl_version#openssl-}" "3.0.0"; then
        openssl_supports_quic=1
        tyblue "OpenSSL版本支持QUIC，启用HTTP/3编译选项"
    else
        yellow "OpenSSL版本不支持QUIC，将不启用HTTP/3"
    fi


    sed -i "s/OPTIMIZE[ \\t]*=>[ \\t]*'-O'/OPTIMIZE          => '-O3'/g" src/http/modules/perl/Makefile.PL
    sed -i 's/NGX_PERL_CFLAGS="$CFLAGS `$NGX_PERL -MExtUtils::Embed -e ccopts`"/NGX_PERL_CFLAGS="`$NGX_PERL -MExtUtils::Embed -e ccopts` $CFLAGS"/g' auto/lib/perl/conf
    sed -i 's/NGX_PM_CFLAGS=`$NGX_PERL -MExtUtils::Embed -e ccopts`/NGX_PM_CFLAGS="`$NGX_PERL -MExtUtils::Embed -e ccopts` $CFLAGS"/g' auto/lib/perl/conf
    #./configure --prefix="${nginx_prefix}" --user=root --group=root --with-threads --with-file-aio --with-http_ssl_module --with-http_v2_module --with-http_realip_module --with-http_addition_module --with-http_xslt_module=dynamic --with-http_image_filter_module=dynamic --with-http_geoip_module=dynamic --with-http_sub_module --with-http_dav_module --with-http_flv_module --with-http_mp4_module --with-http_gunzip_module --with-http_gzip_static_module --with-http_auth_request_module --with-http_random_index_module --with-http_secure_link_module --with-http_degradation_module --with-http_slice_module --with-http_stub_status_module --with-http_perl_module=dynamic --with-mail=dynamic --with-mail_ssl_module --with-stream=dynamic --with-stream_ssl_module --with-stream_realip_module --with-stream_geoip_module=dynamic --with-stream_ssl_preread_module --with-google_perftools_module --with-compat --with-cc-opt="${cflags[*]}" --with-openssl="../$openssl_version" --with-openssl-opt="${cflags[*]}"
    #--with-select_module --with-poll_module --with-cpp_test_module --with-pcre --with-pcre-jit --with-libatomic
    #./configure --prefix=/usr/local/nginx --with-openssl=../$openssl_version --with-mail=dynamic --with-mail_ssl_module --with-stream=dynamic --with-stream_ssl_module --with-stream_realip_module --with-stream_geoip_module=dynamic --with-stream_ssl_preread_module --with-http_ssl_module --with-http_v2_module --with-http_realip_module --with-http_addition_module --with-http_xslt_module=dynamic --with-http_image_filter_module=dynamic --with-http_geoip_module=dynamic --with-http_sub_module --with-http_dav_module --with-http_flv_module --with-http_mp4_module --with-http_gunzip_module --with-http_gzip_static_module --with-http_auth_request_module --with-http_random_index_module --with-http_secure_link_module --with-http_degradation_module --with-http_slice_module --with-http_stub_status_module --with-http_perl_module=dynamic --with-pcre --with-libatomic --with-compat --with-cpp_test_module --with-google_perftools_module --with-file-aio --with-threads --with-poll_module --with-select_module --with-cc-opt="-Wno-error ${cflags[*]}"

      # 构建配置参数数组
    local configure_args=(
        "--prefix=${nginx_prefix}"
        "--user=root"
        "--group=root"
        "--with-threads"
        "--with-file-aio"
        "--with-http_ssl_module"
        "--with-http_v2_module"
        "--with-http_realip_module"
        "--with-http_addition_module"
        "--with-http_xslt_module"
        "--with-http_image_filter_module=dynamic"
        "--with-http_geoip_module"
        "--with-http_sub_module"
        "--with-http_dav_module"
        "--with-http_flv_module"
        "--with-http_mp4_module"
        "--with-http_gunzip_module"
        "--with-http_gzip_static_module"
        "--with-http_auth_request_module"
        "--with-http_random_index_module"
        "--with-http_secure_link_module"
        "--with-http_degradation_module"
        "--with-http_slice_module"
        "--with-http_stub_status_module"
        "--with-http_perl_module=dynamic"
        "--with-mail=dynamic"
        "--with-mail_ssl_module"
        "--with-stream"
        "--with-stream_ssl_module"
        "--with-stream_realip_module"
        "--with-stream_geoip_module"
        "--with-stream_ssl_preread_module"
        "--with-google_perftools_module"
        "--with-compat"
        "--add-module=../ngx_http_geoip2_module-master"
        "--with-cc-opt=${cflags[*]}"
        "--with-openssl=../$openssl_version"
        "--with-openssl-opt=${cflags[*]}"
    )
    
    # 如果OpenSSL支持QUIC，则添加HTTP/3相关选项
    if [ $openssl_supports_quic -eq 1 ]; then
        configure_args+=("--with-http_v3_module")
        tyblue "已添加 --with-http_v3_module 编译选项"
    fi
    
    # 执行配置
    ./configure "${configure_args[@]}"

    swap_on 480
    if ! make -j$cpu_thread_num; then
        swap_off
        red    "Nginx编译失败！"
       if [ $openssl_supports_quic -eq 1 ]; then
            yellow "可能是HTTP/3编译失败，尝试不启用HTTP/3重新编译..."
            # 移除HTTP/3选项重新编译
            configure_args=("${configure_args[@]/--with-http_v3_module}")
            make clean
            ./configure "${configure_args[@]}"
            if ! make -j$cpu_thread_num; then
                green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
                yellow "在Bug修复前，建议使用Ubuntu最新版系统"
                exit 1
            else
                yellow "HTTP/3编译失败，已使用HTTP/2版本"
                openssl_supports_quic=0
            fi
        else
            green  "欢迎进行Bug report[https://github.com/ywm/Xray-script/issues]，感谢您的支持"
            yellow "在Bug修复前，建议使用Ubuntu最新版系统"
            exit 1
        fi
    fi
    swap_off
    _nginx_http3=$openssl_supports_quic
    cd ..
}

config_service_nginx()
{
    rm -rf $nginx_service
cat > $nginx_service << EOF
[Unit]
Description=The NGINX HTTP and reverse proxy server
After=syslog.target network-online.target remote-fs.target nss-lookup.target
Wants=network-online.target

[Service]
Type=forking
User=root
ExecStartPre=/bin/rm -rf /dev/shm/nginx
ExecStartPre=/bin/mkdir /dev/shm/nginx
ExecStartPre=/bin/chmod 711 /dev/shm/nginx
ExecStartPre=/bin/mkdir /dev/shm/nginx/tcmalloc
ExecStartPre=/bin/chmod 0777 /dev/shm/nginx/tcmalloc
ExecStart=${nginx_prefix}/sbin/nginx
ExecReload=${nginx_prefix}/sbin/nginx -t
ExecReload=${nginx_prefix}/sbin/nginx -s reload
ExecStop=${nginx_prefix}/sbin/nginx -s stop
ExecStopPost=/bin/rm -rf /dev/shm/nginx
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF
    chmod 644 $nginx_service
    systemctl daemon-reload
}
install_nginx_part1()
{
    green "正在安装Nginx。。。"
    cd "${nginx_version}"
    make install
    cd ..
    rm -rf "${nginx_version}"
    rm -rf "$openssl_version"
}
install_nginx_part2()
{
    mkdir ${nginx_prefix}/conf.d
    touch $nginx_config
    # 如果 custom.d 不存在则创建
    if [ ! -d "${nginx_prefix}/custom.d" ]; then
       mkdir -p "${nginx_prefix}/custom.d"
    fi

    # 如果 location.conf 不存在则创建
    if [ ! -f "${nginx_prefix}/custom.d/location.conf" ]; then
      touch "${nginx_prefix}/custom.d/location.conf"
    fi
    # 如果 certs 不存在则创建（更新nginx时已被备份恢复）
    [ ! -d "${nginx_prefix}/certs" ] && mkdir ${nginx_prefix}/certs
    
      # 生成自签名证书
    generate_self_signed_cert
    
    mkdir ${nginx_prefix}/html/issue_certs
cat > ${nginx_prefix}/conf/issue_certs.conf << EOF
events {
    worker_connections  1024;
}
http {
    server {
        listen [::]:80 ipv6only=off;
        root ${nginx_prefix}/html/issue_certs;
    }
}
EOF
cat > ${nginx_prefix}/conf.d/nextcloud.conf <<EOF
    client_max_body_size 0;
    #client_body_timeout 300s;
    fastcgi_buffers 64 4K;
    gzip on;
    gzip_vary on;
    gzip_comp_level 4;
    gzip_min_length 256;
    gzip_proxied expired no-cache no-store private no_last_modified no_etag auth;
    gzip_types application/atom+xml application/javascript application/json application/ld+json application/manifest+json application/rss+xml application/vnd.geo+json application/vnd.ms-fontobject application/x-font-ttf application/x-web-app-manifest+json application/xhtml+xml application/xml font/opentype image/bmp image/svg+xml image/x-icon text/cache-manifest text/css text/plain text/vcard text/vnd.rim.location.xloc text/vtt text/x-component text/x-cross-domain-policy;
    add_header Referrer-Policy                      "no-referrer"   always;
    add_header X-Content-Type-Options               "nosniff"       always;
    add_header X-Download-Options                   "noopen"        always;
    add_header X-Frame-Options                      "SAMEORIGIN"    always;
    add_header X-Permitted-Cross-Domain-Policies    "none"          always;
    add_header X-Robots-Tag                         "none"          always;
    add_header X-XSS-Protection                     "1; mode=block" always;
    fastcgi_hide_header X-Powered-By;
    index index.php index.html /index.php\$request_uri;
    location = / {
        if ( \$http_user_agent ~ ^DavClnt ) {
            return 302 https://\$host/remote.php/webdav/\$is_args\$args;
        }
    }
    location = /robots.txt {
        allow all;
        log_not_found off;
        access_log off;
    }
    location ^~ /.well-known {
        location = /.well-known/carddav { return 301 https://\$host/remote.php/dav/; }
        location = /.well-known/caldav  { return 301 https://\$host/remote.php/dav/; }
        location /.well-known/acme-challenge    { try_files \$uri \$uri/ =404; }
        location /.well-known/pki-validation    { try_files \$uri \$uri/ =404; }
        return 301 https://\$host/index.php\$request_uri;
    }
    location ~ ^/(?:build|tests|config|lib|3rdparty|templates|data)(?:$|/)  { return 404; }
    location ~ ^/(?:\\.|autotest|occ|issue|indie|db_|console)                { return 404; }
    location ~ \\.php(?:$|/) {
        rewrite ^/(?!index|remote|public|cron|core\\/ajax\\/update|status|ocs\\/v[12]|updater\\/.+|oc[ms]-provider\\/.+|.+\\/richdocumentscode\\/proxy) /index.php\$request_uri;
        fastcgi_split_path_info ^(.+?\\.php)(/.*)$;
        set \$path_info \$fastcgi_path_info;
        try_files \$fastcgi_script_name =404;
        include fastcgi.conf;
        fastcgi_param PATH_INFO \$path_info;
        fastcgi_param REMOTE_ADDR 127.0.0.1;
        fastcgi_param SERVER_PORT 443;
        fastcgi_param HTTPS on;
        fastcgi_param modHeadersAvailable true;
        fastcgi_param front_controller_active true;
        fastcgi_pass unix:/dev/shm/php-fpm/php-fpm.sock;
        fastcgi_intercept_errors on;
        fastcgi_request_buffering off;
        fastcgi_read_timeout 24h;
        fastcgi_max_temp_file_size 0;
    }
    location ~ \\.(?:css|js|svg|gif|png|jpg|ico)$ {
        try_files \$uri /index.php\$request_uri;
        expires 6M;
        access_log off;
    }
    location ~ \\.woff2?$ {
        try_files \$uri /index.php\$request_uri;
        expires 7d;
        access_log off;
    }
    location /remote {
        return 301 https://\$host/remote.php\$request_uri;
    }
    location / {
        try_files \$uri \$uri/ /index.php\$request_uri;
    }
EOF
    config_service_nginx
    systemctl enable nginx
    nginx_is_installed=1
    [ $xray_is_installed -eq 1 ] && is_installed=1 || is_installed=0
    install_geoip2_database
}


install_geodata() {
    mkdir -p /usr/local/share/xray
    local geoip_tmp="/usr/local/share/xray/geoip.dat.tmp"
    local geosite_tmp="/usr/local/share/xray/geosite.dat.tmp"
    if wget -O "$geoip_tmp" https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat && [ -s "$geoip_tmp" ]; then
        mv -f "$geoip_tmp" /usr/local/share/xray/geoip.dat
    else
        rm -f "$geoip_tmp"
        red "geoip.dat 下载失败！"
        return 1
    fi
    if wget -O "$geosite_tmp" https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat && [ -s "$geosite_tmp" ]; then
        mv -f "$geosite_tmp" /usr/local/share/xray/geosite.dat
    else
        rm -f "$geosite_tmp"
        red "geosite.dat 下载失败！"
        return 1
    fi
    green "Xray geodata 已下载完成"
}

install_geoip2_database() {
    green "正在下载 GeoLite2 数据库 (Loyalsoldier)..."
    mkdir -p /usr/local/share/GeoIP2
    local db_dir="/usr/local/share/GeoIP2"
    local db_file="${db_dir}/GeoLite2-Country.mmdb"
    local db_tmp="${db_file}.tmp"

    if ! wget -O "${db_tmp}" "https://github.com/Loyalsoldier/geoip/releases/latest/download/Country.mmdb" || [ ! -s "${db_tmp}" ]; then
        rm -f "${db_tmp}"
        red    "GeoLite2 数据库下载失败！"
        yellow "请手动下载并放到: ${db_file}"
        yellow "按回车键继续..."
        read -r -s -n 1 || true
        return 1
    fi
    mv -f "${db_tmp}" "${db_file}"
    green "GeoLite2 数据库已安装到: ${db_file}"
}

install_geodata_updater_script() {
    local updater="/usr/local/bin/update-xray-geodata.sh"
    cat > "$updater" <<EOF
#!/usr/bin/env bash
set -euo pipefail

LOG_FILE="/var/log/xray-geodata-update.log"
XRAY_DIR="/usr/local/share/xray"
GEOIP2_DIR="/usr/local/share/GeoIP2"
NGINX_BIN="${nginx_prefix}/sbin/nginx"

log() {
    printf '[%s] %s\n' "\$(date '+%Y-%m-%d %H:%M:%S')" "\$1" | tee -a "\$LOG_FILE"
}

download_and_replace() {
    local url="\$1"
    local target="\$2"
    local tmp="\${target}.tmp"
    local old_hash="" new_hash=""

    mkdir -p "\$(dirname "\$target")"
    if ! wget -q --timeout=30 --tries=3 -O "\$tmp" "\$url" || [ ! -s "\$tmp" ]; then
        rm -f "\$tmp"
        log "ERROR: 下载失败，保留原文件: \$target"
        return 2
    fi

    [ -f "\$target" ] && old_hash="\$(sha256sum "\$target" | awk '{print \$1}')"
    new_hash="\$(sha256sum "\$tmp" | awk '{print \$1}')"

    if [ "\$old_hash" = "\$new_hash" ]; then
        rm -f "\$tmp"
        log "INFO: 无变化，跳过替换: \$target"
        return 0
    fi

    mv -f "\$tmp" "\$target"
    log "INFO: 已更新: \$target"
    return 10
}

xray_changed=0
nginx_changed=0
rc=0

download_and_replace "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat" "\${XRAY_DIR}/geoip.dat" || rc=\$?
[ "\$rc" -eq 10 ] && xray_changed=1

rc=0
download_and_replace "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat" "\${XRAY_DIR}/geosite.dat" || rc=\$?
[ "\$rc" -eq 10 ] && xray_changed=1

rc=0
download_and_replace "https://github.com/Loyalsoldier/geoip/releases/latest/download/Country.mmdb" "\${GEOIP2_DIR}/GeoLite2-Country.mmdb" || rc=\$?
[ "\$rc" -eq 10 ] && nginx_changed=1

if [ "\$nginx_changed" -eq 1 ] && systemctl -q is-active nginx; then
    if "\$NGINX_BIN" -t >/dev/null 2>&1; then
        systemctl reload nginx && log "INFO: Nginx 已平滑重载 (reload)"
    else
        log "ERROR: Nginx 配置校验失败，跳过重载"
    fi
fi

if [ "\$xray_changed" -eq 1 ] && systemctl -q is-active xray; then
    systemctl restart xray && log "INFO: Xray 已重启以加载新 geodata"
fi

if [ "\$nginx_changed" -eq 0 ] && [ "\$xray_changed" -eq 0 ]; then
    log "INFO: 数据库均无更新，无需重载/重启服务"
fi
EOF
    chmod 755 "$updater"
}

manage_geodata_update() {
    local updater="/usr/local/bin/update-xray-geodata.sh"
    local log_file="/var/log/xray-geodata-update.log"
    local cron_tag="# xray-geodata-auto-update"
    local cron_job="0 4 * * 0 ${updater} >/dev/null 2>&1 ${cron_tag}"

    while true; do
        local cron_status="未开启"
        if crontab -l 2>/dev/null | grep -Fq "$cron_tag"; then
            cron_status="已开启 (每周日 04:00)"
        fi

        echo -e "\n\n"
        tyblue "----------- Geo 数据库更新管理 -----------"
        tyblue " 包含: geoip.dat / geosite.dat (Xray) + GeoLite2-Country.mmdb (Nginx)"
        tyblue " 定时更新状态: ${cron_status}"
        echo
        tyblue " 1. 立即更新全部 Geo 数据库"
        tyblue " 2. 开启每周自动定时更新 (每周日 04:00)"
        tyblue " 3. 关闭自动定时更新"
        tyblue " 4. 查看更新日志"
        yellow " 0. 返回"
        echo
        purple " 说明: 仅在下载文件哈希发生变化时才操作服务："
        purple "       - Nginx 使用 reload 平滑重载（不断现有连接）"
        purple "       - Xray 需 restart 重启加载新规则"
        echo

        local sub_choice=""
        while [[ ! "$sub_choice" =~ ^[0-4]$ ]]; do
            read -p "您的选择是：" sub_choice
        done

        case "$sub_choice" in
            0)
                return 0
                ;;
            1)
                install_geodata_updater_script
                green "正在检查并更新 Geo 数据库..."
                "$updater"
                ;;
            2)
                if [ "$release" == "centos" ] || [ "$release" == "rhel" ] || [ "$release" == "fedora" ]; then
                    check_important_dependence_installed "" "cronie"
                else
                    check_important_dependence_installed "cron" ""
                fi
                install_geodata_updater_script
                (crontab -l 2>/dev/null | grep -Fv "$cron_tag" || true; echo "$cron_job") | crontab -
                green "已开启每周日 04:00 自动更新 Geo 数据库！"
                ;;
            3)
                (crontab -l 2>/dev/null | grep -Fv "$cron_tag" || true) | crontab -
                green "已关闭 Geo 数据库自动定时更新！"
                ;;
            4)
                if [ -f "$log_file" ]; then
                    tail -n 30 "$log_file"
                else
                    yellow "暂无更新日志 (${log_file})"
                fi
                ;;
        esac
    done
}

#安装/更新Xray
install_update_xray()
{
    green "正在安装/更新Xray。。。。"
    local xray_was_running=0
    if systemctl -q is-active xray; then
        xray_was_running=1
    fi
    mkdir -p /var/log/xray
    
    # 保留本项目的多文件启动方式，由本函数在配置就绪后重启。
    if ! bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install --without-geodata --without-logfiles --no-update-service --manually-restart-later && ! bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install --without-geodata --without-logfiles --no-update-service --manually-restart-later; then
        red    "安装/更新Xray失败"
        yellow "按回车键继续或者按Ctrl+c终止"
        read -r -s -n 1 || true
        return 1
    fi
    # 增加了安装xray geodata，是用了mihomo的数据源
    install_geodata

    # 生成并保存privateKey
    green "正在生成Xray REALITY私钥..."
    if [ -f /usr/local/etc/xray/reality_keys.json ]; then
        yellow "REALITY密钥文件已存在，跳过生成"
    else
        mkdir -p /usr/local/etc/xray
        /usr/local/bin/xray x25519 > /usr/local/etc/xray/reality_keys.json
        green "REALITY密钥已生成并保存到 /usr/local/etc/xray/reality_keys.json"
    fi

    # 删除官方安装脚本创建的 drop-in 配置（它会覆盖我们的设置）
    rm -rf /etc/systemd/system/xray.service.d
    rm -rf /etc/systemd/system/xray@.service
    rm -rf /etc/systemd/system/xray@.service.d
    
    # 创建多文件配置目录
    mkdir -p "$xray_config_dir"

    # 覆盖写入完整的 systemd 服务文件
    cat > /etc/systemd/system/xray.service <<EOF
[Unit]
Description=Xray Service
Documentation=https://github.com/xtls
After=network.target nss-lookup.target

# This file has been edited by Xray-TLS-Web setup script
[Service]
User=root
LimitNOFILE=65535
CapabilityBoundingSet=CAP_NET_BIND_SERVICE CAP_NET_RAW
AmbientCapabilities=CAP_NET_BIND_SERVICE CAP_NET_RAW
NoNewPrivileges=true

# 启动前清理并创建 /dev/shm/xray
ExecStartPre=/bin/rm -rf /dev/shm/xray
ExecStartPre=/bin/mkdir -p /dev/shm/xray
ExecStartPre=/bin/chmod 711 /dev/shm/xray

# 使用多文件配置目录
ExecStart=/usr/local/bin/xray run -confdir ${xray_config_dir}

# 停止后清理
ExecStopPost=/bin/rm -rf /dev/shm/xray

Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable xray
    
    # 根据更新前的状态恢复服务，避免安装器改变状态后漏掉重启。
    if [ "$xray_was_running" -eq 1 ]; then
        xray_test_config || return 1
        systemctl restart xray || return 1
    fi
    
    xray_is_installed=1
    [[ $nginx_is_installed -eq 1 ]] && is_installed=1 || is_installed=0
}



#证书有效期判断
check_cert_valid()
{
    local cert_file="$1"
    local renew_before_days="${2:-15}"
    local is_wildcard="${3:-0}"  # 新增：是否为泛域名证书

    [ ! -f "$cert_file" ] && return 1

    local not_before not_after
    not_before="$(openssl x509 -in "$cert_file" -noout -startdate 2>/dev/null | cut -d= -f2)"
    not_after="$(openssl x509 -in "$cert_file" -noout -enddate 2>/dev/null | cut -d= -f2)"

    [ -z "$not_before" ] || [ -z "$not_after" ] && return 1

    # 检查证书中的 SAN 是否为泛域名
    if [ $is_wildcard -eq 1 ]; then
        if ! openssl x509 -in "$cert_file" -noout -text 2>/dev/null | grep -q "DNS:\*\."; then
            yellow "证书不是泛域名证书，需要重新申请"
            return 1
        fi
    fi

    local now_ts nb_ts na_ts renew_ts
    now_ts="$(date +%s)"
    nb_ts="$(date -d "$not_before" +%s 2>/dev/null)"
    na_ts="$(date -d "$not_after" +%s 2>/dev/null)"

    [ -z "$nb_ts" ] || [ -z "$na_ts" ] && return 1

    renew_ts="$((na_ts - renew_before_days * 86400))"

    [ "$now_ts" -ge "$nb_ts" ] && [ "$now_ts" -lt "$renew_ts" ]
}



# 将 CF 凭据写入 acme.sh 的 account.conf
# acme.sh 通过 source account.conf 读取 SAVED_ 前缀的变量，因此直接写入文件即可
write_cf_to_acme_account_conf()
{
    local cf_email="$1"
    local cf_key="$2"
    local account_conf="$HOME/.acme.sh/account.conf"
    local account_conf_tmp="${account_conf}.tmp"

    if [ -z "$cf_email" ] || [ -z "$cf_key" ]; then
        return 1
    fi
    if [ ! -f "$account_conf" ]; then
        printf '[WARN] write_cf_to_acme_account_conf: %s not found\n' "$account_conf" >&2
        return 1
    fi

    # 先过滤掉旧的 CF 凭据行，再写入新值（acme.sh 以 source 方式读取本文件）
    if ! (umask 077; awk '!/^SAVED_CF_Email=/ && !/^SAVED_CF_Key=/' "$account_conf" > "$account_conf_tmp"); then
        rm -f "$account_conf_tmp"
        return 1
    fi
    {
        printf 'SAVED_CF_Email=%q\n' "$cf_email"
        printf 'SAVED_CF_Key=%q\n' "$cf_key"
    } >> "$account_conf_tmp" || { rm -f "$account_conf_tmp"; return 1; }
    chmod 600 "$account_conf_tmp" || { rm -f "$account_conf_tmp"; return 1; }
    mv "$account_conf_tmp" "$account_conf" || { rm -f "$account_conf_tmp"; return 1; }
    return 0
}

# 同步 CF 凭据到 acme.sh account.conf（仅在缺少时写入）
# 同步失败不阻断证书申请：凭据已通过环境变量传给 acme.sh，申请成功后 acme.sh 也会自行保存
sync_cf_to_acme_sh()
{
    [ -f "$HOME/.acme.sh/acme.sh" ] || return 0
    [ -n "${CF_Email:-}" ] || return 0
    [ -n "${CF_Key:-}" ] || return 0

    local account_conf="$HOME/.acme.sh/account.conf"
    if [ -f "$account_conf" ] && grep -q "^SAVED_CF_Email=" "$account_conf" && grep -q "^SAVED_CF_Key=" "$account_conf"; then
        return 0
    fi

    if write_cf_to_acme_account_conf "$CF_Email" "$CF_Key"; then
        return 0
    fi

    printf '[WARN] sync_cf_to_acme_sh: cannot save credentials to account.conf; auto-renew may need manual setup\n' >&2
    return 0
}



# 获取并保存 Cloudflare API 凭据
read_cf_api()
{
    local cf_api_file="${nginx_prefix}/certs/cf_api.conf"

    # 如果文件已存在，加载变量并同步到 acme.sh account.conf
    if [ -f "$cf_api_file" ]; then
        # 凭据文件损坏时不应中断安装，加载期间临时关闭 errexit
        local source_rc=0
        set +e
        source "$cf_api_file"
        source_rc=$?
        set -e
        if [ $source_rc -eq 0 ] && [ -n "${CF_Email:-}" ] && [ -n "${CF_Key:-}" ]; then
            export CF_Email CF_Key
            sync_cf_to_acme_sh
            return 0
        fi
        printf '[WARN] read_cf_api: saved credential file unusable; asking again\n' >&2
    fi

    echo -e "\n"
    tyblue "-------------------- Cloudflare API 配置 --------------------"
    tyblue " 申请泛域名证书需要通过 DNS 验证，请提供您的 Global API Key。"
    tyblue " 您可以在 CF 控制面板 -> 我的个人资料 -> API 令牌 中找到它。"
    echo
    
    local cf_email=""
    while [[ ! "$cf_email" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,4}$ ]]
    do
        read -p "请输入 Cloudflare 注册邮箱: " cf_email
    done

    local cf_key=""
    while [ -z "$cf_key" ]
    do
        read -p "请输入 Cloudflare Global API Key: " cf_key
    done

    # 凭据先进入当前环境，保证本次证书申请一定可用
    CF_Email="$cf_email"
    CF_Key="$cf_key"
    export CF_Email CF_Key

    # 写入文件方便下次自动加载（失败只影响下次免输入，不影响本次申请）
    if ! mkdir -p "${nginx_prefix}/certs" \
        || ! printf 'export CF_Email=%q\n' "$cf_email" > "$cf_api_file" \
        || ! printf 'export CF_Key=%q\n' "$cf_key" >> "$cf_api_file" \
        || ! chmod 600 "$cf_api_file"; then
        printf '[WARN] read_cf_api: cannot save credential file %s\n' "$cf_api_file" >&2
    fi

    # 同步写入 acme.sh 的 account.conf，确保自动续期能正常工作
    sync_cf_to_acme_sh
}



# 获取泛域名证书 参数: 域名位置 (此时 $1 通常指向主域名)
get_cert()
{
    local main_domain="${true_domain_list[0]}"
    local cert_file="${nginx_prefix}/certs/${main_domain}.cer"
    local key_file="${nginx_prefix}/certs/${main_domain}.key"
    local wildcard_marker="${nginx_prefix}/certs/.wildcard_cert"
    local acme_cert_dir="$HOME/.acme.sh/${main_domain}_ecc"

    # 检查是否需要申请证书
    # 必须同时满足：证书文件存在、证书有效、acme.sh 有对应的域名配置记录
    if [ -f "$cert_file" ] && [ -f "$key_file" ] && [ -f "$wildcard_marker" ]; then
        if [ -d "$acme_cert_dir" ]; then
            if check_cert_valid "$cert_file" 15 1; then
                green "泛域名证书 ${main_domain} 仍在有效期内，跳过申请。"
                # 确保 CF 凭据同步到 acme.sh（处理历史遗留问题）
                read_cf_api
                return 0
            fi
        else
            yellow "证书文件存在但 acme.sh 缺少域名配置记录，需要重新申请"
        fi
    fi

    # 如果存在旧的单域名证书，提示用户
    if [ -f "$cert_file" ] && [ ! -f "$wildcard_marker" ]; then
        yellow "检测到旧的单域名证书，将替换为泛域名证书"
        rm -f "$cert_file" "$key_file"
    fi

    green "证书不存在或已过期，开始申请泛域名证书..."

    # 获取 CF 凭据
    if ! read_cf_api; then
        red "读取或保存 Cloudflare API 配置失败"
        return 1
    fi

    # 准备申请环境 - 临时停止 xray 以避免配置冲突
    local xray_was_running=0
    if systemctl -q is-active xray; then
        xray_was_running=1
        safe_stop xray
    fi

    # 申请泛域名证书
    green "正在申请泛域名证书: ${main_domain} 和 *.${main_domain}"
    
    if ! $HOME/.acme.sh/acme.sh --issue --dns dns_cf \
        -d "${main_domain}" \
        -d "*.${main_domain}" \
        -k ec-384 --server letsencrypt --debug; then
        
        red "泛域名证书申请失败！"
        red "请检查: 1. CF API Key/Email 是否正确; 2. 域名是否在当前 CF 账号下; 3. 网络是否通畅。"
        [ $xray_was_running -eq 1 ] && systemctl start xray
        return 1
    fi

    # 申请成功说明凭据有效，此时才写入 acme.sh，覆盖可能存在的旧凭据供自动续期使用
    if ! write_cf_to_acme_account_conf "${CF_Email:-}" "${CF_Key:-}"; then
        printf '[WARN] get_cert: cannot save credentials to account.conf; auto-renew may need manual setup\n' >&2
    fi

    # 安装证书
    if ! $HOME/.acme.sh/acme.sh --installcert -d "${main_domain}" --ecc \
        --key-file "$key_file" \
        --fullchain-file "$cert_file" \
        --reloadcmd "systemctl restart xray nginx"; then
        
        red "证书安装失败！"
        [ $xray_was_running -eq 1 ] && systemctl start xray
        return 1
    fi

    # 创建泛域名证书标记文件
    touch "$wildcard_marker"
    echo "Wildcard certificate for *.${main_domain}" > "$wildcard_marker"

    [ $xray_was_running -eq 1 ] && systemctl start xray
    green "泛域名证书部署成功！"
    return 0
}


get_all_certs()
{
    local i
    for ((i=0;i<${#domain_list[@]};i++))
    do
        if ! get_cert "$i"; then
            red    "域名\"${true_domain_list[$i]}\"证书申请失败！"
            yellow "请检查："
            yellow "    1.域名是否解析正确"
            yellow "    2.vps防火墙80端口是否开放"
            yellow "并在安装/重置域名完成后，使用脚本主菜单\"重置域名\"选项修复"
            yellow "按回车键继续。。。"
            read -r -s -n 1 || true
        fi
    done
}

validate_xhttp_path()
{
    if [[ ! "${1:-}" =~ ^(/[a-zA-Z0-9_-]+)+/?$ ]]; then
        red "XHTTP path 无效：请使用 / 开头的字母、数字、下划线或短横线路径"
        return 1
    fi
}

#nginx 配置
config_nginx()
{
    validate_xhttp_path "${path:-}" || return 1
    local xhttp_path_base="${path%/}"
    # 检查域名列表是否有效 - 需要至少3个域名 (REALITY, Trojan, XHTTP)
    if [[ ${#domain_list[@]} -lt 3 ]]; then
        red "错误: 域名列表不完整 (需要3个域名，当前: ${#domain_list[@]})"
        yellow "domain_list: ${domain_list[*]:-}"
        yellow "请检查 nginx.conf 中的 #domain_list= 注释行"
        return 1
    fi
    if [[ -z "${domain_list[0]:-}" ]] || [[ -z "${domain_list[1]:-}" ]] || [[ -z "${domain_list[2]:-}" ]]; then
        red "错误: 域名列表包含空值"
        yellow "domain_list[0]=${domain_list[0]:-}, [1]=${domain_list[1]:-}, [2]=${domain_list[2]:-}"
        return 1
    fi

    # 每次生成配置都检测已安装的 Nginx，复用二进制时不会执行编译函数。
    local nginx_build_info
    if ! nginx_build_info=$("${nginx_prefix}/sbin/nginx" -V 2>&1); then
        red "无法检测已安装 Nginx 的编译选项，停止生成配置"
        return 1
    fi
    _nginx_http3=0
    if [[ " $nginx_build_info " == *" --with-http_v3_module "* ]]; then
        _nginx_http3=1
    fi

    # 一次性生成完整的 Nginx 配置,避免多次 cat 拼接导致的问题
    cat > ${nginx_prefix}/conf/nginx.conf <<EOF
user  root root;
worker_processes  auto;
worker_rlimit_nofile 65535;

#error_log  logs/error.log;
error_log ${nginx_prefix}/logs/error.log crit;
google_perftools_profiles /dev/shm/nginx/tcmalloc/tcmalloc;

events {
    worker_connections  4096;
}

# Stream 模块 - SNI 分流
stream {
    log_format stream_log '\$remote_addr [\$time_local] '
                          '\$ssl_preread_server_name '
                          '\$protocol \$status '
                          '\$bytes_sent \$bytes_received '
                          '\$session_time';

    map \$status \$log_stream_session {
        200     0;
        default 1;
    }

    #access_log ${nginx_prefix}/logs/stream_access.log stream_log buffer=128k flush=3s;
    access_log ${nginx_prefix}/logs/stream_access.log stream_log buffer=128k flush=3s if=\$log_stream_session;

    # Stream 层 GeoIP2 封禁
    geoip2 /usr/local/share/GeoIP2/GeoLite2-Country.mmdb {
        \$geoip2_data_country_code source=\$remote_addr country iso_code;
    }
    map \$geoip2_data_country_code \$blocked_country_stream {
        default    1;
        CN         0;
        CLOUDFLARE 0;
        CLOUDFRONT 0;
    }

    map \$ssl_preread_server_name \$backend_name {
        ${domain_list[0]} reality;  # REALITY 域名
        ${domain_list[1]} trojan;   # Trojan 域名
        ${domain_list[2]} xhttp;    # XHTTP 域名
        www.${true_domain_list[0]} web;
        ${true_domain_list[0]} web;
        default web;
    }

    # 封禁时映射到 blocked upstream，否则走正常后端
    map \$blocked_country_stream \$real_backend {
        0  \$backend_name;
        1  blocked;
    }

    upstream reality {
        server unix:/dev/shm/xray/reality.sock;
    }
    
    upstream trojan {
        server unix:/dev/shm/xray/trojan.sock;
    }
    
    upstream xhttp {
        server unix:/dev/shm/nginx/xhttp_web.sock;
    }
    
    upstream web {
        server unix:/dev/shm/nginx/default_web.sock;
    }

    # 封禁用的空 upstream，连接会立即被拒绝
    upstream blocked {
        server 127.0.0.1:1;
    }
    
    server {
        listen 443;
        listen [::]:443;
        ssl_preread on;
        proxy_protocol on;
        proxy_pass \$real_backend;
    }
}

http {
    include       mime.types;
    default_type  application/octet-stream;

    #access_log ${nginx_prefix}/logs/access.log combined;
    access_log off;
    
    sendfile        on;
    keepalive_timeout  65;

    # HTTP 层 GeoIP2 封禁（与 stream 层独立配置）
    geoip2 /usr/local/share/GeoIP2/GeoLite2-Country.mmdb {
        \$geoip2_data_country_code country iso_code;
    }
    map \$geoip2_data_country_code \$blocked_country {
        default    1;
        CN         0;
        CLOUDFLARE 0;
        CLOUDFRONT 0;
    }

    map "\$blocked_country:\$uri" \$blocked_country_xhttp {
        default \$blocked_country;
        ~^1:${xhttp_path_base}(/|$) 0;
    }

    # HTTP 80 重定向到主域名的伪装站
    server {
        listen 80 reuseport default_server;
        listen [::]:80 reuseport default_server;
        return 301 https://${true_domain_list[0]}\$request_uri;
    }

EOF

    # 使用参数化函数添加 SSL server 块 (在 heredoc 结束后执行)
    add_ssl_server_block "/dev/shm/nginx/xhttp_web.sock" "${domain_list[2]}" "XHTTP Web 服务器"
    add_ssl_server_block "/dev/shm/nginx/reality_web.sock" "${domain_list[0]}" "REALITY Web 服务器"
    add_ssl_server_block "/dev/shm/nginx/trojan_web.sock" "${domain_list[1]}" "Trojan Web 服务器"

    # 默认 Web 服务器 (处理未匹配的 SNI)
    add_ssl_server_block "/dev/shm/nginx/default_web.sock" "${true_domain_list[0]} www.${true_domain_list[0]} _" "默认 Web 服务器 (处理未匹配的 SNI)"

    # 关闭 http 块并添加配置注释
    cat >> ${nginx_prefix}/conf/nginx.conf <<EOF
}
#-----------------不要修改以下内容----------------
#domain_list=${domain_list[*]}
#true_domain_list=${true_domain_list[*]}
#domain_config_list=${domain_config_list[*]}
#pretend_list=${pretend_list[*]}
#subdomain_prefix_list=${subdomain_prefix_list[*]}
#ipv6_download_domain=${ipv6_download_domain}
#xhttp_cdn_domain=${xhttp_cdn_domain}
EOF

}

add_pretend_config_to_file()
{
    # 因为 pretend_list 只有一个元素,所以固定使用索引 0
    local index=0
    
    if [ "${pretend_list[$index]}" == "1" ]; then
        cat >> ${nginx_prefix}/conf/nginx.conf <<'EOF'
        location / {
            proxy_set_header X-Forwarded-For 127.0.0.1;
            proxy_set_header Host $http_host;
            proxy_redirect off;
            proxy_pass http://unix:/dev/shm/cloudreve/cloudreve.sock;
            client_max_body_size 0;
        }
EOF
    elif [ "${pretend_list[$index]}" == "2" ]; then
        cat >> ${nginx_prefix}/conf/nginx.conf <<EOF
        root ${nginx_prefix}/html/${true_domain_list[$index]};
        include ${nginx_prefix}/conf.d/nextcloud.conf;
EOF
    elif [ "${pretend_list[$index]}" == "3" ]; then
        cat >> ${nginx_prefix}/conf/nginx.conf <<'EOF'
        location / {
            return 403;
        }
EOF
    elif [ "${pretend_list[$index]}" == "4" ]; then
        cat >> ${nginx_prefix}/conf/nginx.conf <<EOF
        root ${nginx_prefix}/html/${true_domain_list[$index]};
EOF
    else
        cat >> ${nginx_prefix}/conf/nginx.conf <<EOF
        location / {
            proxy_pass ${pretend_list[$index]};
            proxy_set_header referer "${pretend_list[$index]}";
        }
EOF
    fi
}


# 添加 SSL server 块到 nginx 配置
# 参数：$1=socket 路径，$2=server_name, $3=注释描述
add_ssl_server_block()
{
    local listen_sock="$1"
    local server_name="$2"
    local comment="$3"
    local listen_options="ssl proxy_protocol"
    local country_variable='$blocked_country'
    if [[ "$listen_sock" == "/dev/shm/nginx/xhttp_web.sock" ]]; then
        country_variable='$blocked_country_xhttp'
    fi
    # Trojan 回落已由 Xray 解密，后端只接收 PROXY 头和明文应用数据。
    if [[ "$listen_sock" == "/dev/shm/nginx/trojan_web.sock" ]]; then
        listen_options="proxy_protocol"
    fi

    cat >> ${nginx_prefix}/conf/nginx.conf <<EOF

# ${comment}
server {
    listen unix:${listen_sock} ${listen_options};
    http2 on;
EOF

    # 仅 XHTTP server 支持 HTTP/3 (QUIC 需要 UDP 端口，不能用于 Unix socket)
    if [ "${_nginx_http3:-0}" -eq 1 ] && [[ "$listen_sock" == "/dev/shm/nginx/xhttp_web.sock" ]]; then
        cat >> ${nginx_prefix}/conf/nginx.conf <<EOF
    listen 443 quic reuseport;
    listen [::]:443 quic reuseport;
    add_header Alt-Svc 'h3=":443"; ma=86400' always;
EOF
    fi

    cat >> ${nginx_prefix}/conf/nginx.conf <<EOF
    set_real_ip_from unix:;
    real_ip_header proxy_protocol;

    server_name ${server_name};

    ssl_certificate ${nginx_prefix}/certs/${true_domain_list[0]}.cer;
    ssl_certificate_key ${nginx_prefix}/certs/${true_domain_list[0]}.key;

    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-ECDSA-CHACHA20-POLY1305;
    ssl_prefer_server_ciphers on;

    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload" always;
    if (${country_variable}) { return 403; }
    include ${nginx_prefix}/custom.d/location.conf;

EOF
    if [[ "$listen_sock" == "/dev/shm/nginx/xhttp_web.sock" ]]; then
        local xhttp_path_base="${path%/}"
        local location_match
        for location_match in "= ${xhttp_path_base}" "^~ ${xhttp_path_base}/"; do
            cat >> ${nginx_prefix}/conf/nginx.conf <<EOF
    location ${location_match} {
        grpc_pass grpc://unix:/dev/shm/xray/xhttp.sock;
        grpc_set_header Host \$host;
        grpc_set_header X-Forwarded-For \$remote_addr;
        grpc_set_header X-Xray-Trusted-Proxy "1";
        grpc_read_timeout 3600s;
        grpc_send_timeout 3600s;
        client_max_body_size 0;
    }

EOF
        done
    fi
    add_pretend_config_to_file
    echo "}" >> ${nginx_prefix}/conf/nginx.conf
}

# 生成自签名证书(仅用于REALITY回落，实际不会被验证)
generate_self_signed_cert()
{
    if [ ! -f "${nginx_prefix}/certs/self-signed.crt" ]; then
        green "生成自签名证书(用于REALITY回落)..."
        mkdir -p ${nginx_prefix}/certs
        openssl req -x509 -nodes -days 36500 -newkey rsa:2048 \
            -keyout "${nginx_prefix}/certs/self-signed.key" \
            -out "${nginx_prefix}/certs/self-signed.crt" \
            -subj "/C=US/ST=State/L=City/O=Organization/CN=localhost" \
            >/dev/null 2>&1
    fi
}



#配置xray
config_xray()
{
    # 创建多文件配置目录
    mkdir -p "$xray_config_dir"
    
    # 只删除脚本管理的配置文件，保留用户自定义配置
    # 脚本管理的文件编号: 00, 10, 20, 21, 22, 50, 60, 69
    rm -f "${xray_config_dir}/00_"*.json
    rm -f "${xray_config_dir}/10_"*.json
    rm -f "${xray_config_dir}/20_"*.json
    rm -f "${xray_config_dir}/21_"*.json
    rm -f "${xray_config_dir}/22_"*.json
    rm -f "${xray_config_dir}/50_"*.json
    rm -f "${xray_config_dir}/60_"*.json
    rm -f "${xray_config_dir}/69_"*.json
    
    # 删除旧版单文件配置（如果存在）
    rm -f "$xray_config"
    
    # 检查是否有用户自定义配置文件
    local user_configs=$(ls "${xray_config_dir}"/*.json 2>/dev/null | grep -v -E "/(00|10|20|21|22|50|60|69)_" | wc -l)
    if [ "$user_configs" -gt 0 ]; then
        green "检测到 ${user_configs} 个用户自定义配置文件，将保留这些文件"
    fi
    
    # ==================== 00_log.json ====================
    cat > "$xray_config_log" <<EOF
{
    "log": {
        "logLevel": "warning",
        "error": "/var/log/xray/error.log",
        "access": "none"
    }
}
EOF

    # ==================== 10_dns.json ====================
    cat > "$xray_config_dns" <<EOF
{
  "dns": {
    "hosts": {
      "dns.google": [
        "8.8.8.8",
        "8.8.4.4"
      ]
    },
    "servers": [
      {
        "address": "https+local://8.8.4.4/dns-query",
        "domains": [
          "geosite:geolocation-!cn",
          "geosite:google@cn"
        ],
        "expectIPs": [
          "geoip:!cn"
        ],
        "queryStrategy": "UseIPv4"
      },
      "1.1.1.1",
      {
        "address": "localhost",
        "skipFallback": false
      }
    ]
  },
  "policy": {
    "levels": {
      "0": {
        "handshake": 24,
        "connIdle": 320
      }
    }
  }
}
EOF

    # ==================== 20_inbound_reality.json ====================
    generate_reality_inbound_file
    
    # ==================== 21_inbound_trojan.json ====================
    generate_trojan_inbound_file
    
    # ==================== 22_inbound_xhttp.json ====================
    generate_xhttp_inbound_file

    # ==================== 50_routing.json ====================
    cat > "$xray_config_routing" <<'EOF'
{
    "routing": {
        "rules": [
            {
                "type": "field",
                "protocol": ["bittorrent"],
                "outboundTag": "block"
            }
        ]
    }
}
EOF

    # ==================== 60_outbound_direct.json ====================
    cat > "$xray_config_outbound_direct" <<'EOF'
{
    "outbounds": [
        {
            "tag": "direct",
            "protocol": "freedom",
            "settings": {}
        }
    ]
}
EOF

    # ==================== 69_outbound_block_tail.json ====================
    # 文件名含有 tail，确保添加至 outbounds 最后
    cat > "$xray_config_outbound_block" <<'EOF'
{
    "outbounds": [
        {
            "tag": "block",
            "protocol": "blackhole",
            "settings": {}
        }
    ]
}
EOF

    green "Xray 多文件配置已生成到 ${xray_config_dir}/"
}

# 备份用户自定义的 Xray 配置文件
backup_user_xray_configs()
{
    local backup_dir="${1:-}"
    if [ ! -d "$xray_config_dir" ]; then
        return 0
    fi

    # 查找用户自定义配置（非脚本管理的编号），保留文件名中的空格。
    local file
    local user_files=()
    for file in "$xray_config_dir"/*.json; do
        [ -f "$file" ] || continue
        case "${file##*/}" in
            00_*|10_*|20_*|21_*|22_*|50_*|60_*|69_*) continue ;;
        esac
        user_files+=("$file")
    done

    if [ "${#user_files[@]}" -eq 0 ]; then
        yellow "没有检测到用户自定义配置文件" >&2
        return 0
    fi

    if [ -z "$backup_dir" ]; then
        backup_dir=$(mktemp -d /tmp/xray_user_configs_backup_XXXXXXXX) || return 1
    fi
    mkdir -p "$backup_dir" || return 1

    green "正在备份用户自定义配置到: $backup_dir" >&2
    for file in "${user_files[@]}"; do
        cp -p "$file" "$backup_dir/" || return 1
        green "  已备份: ${file##*/}" >&2
    done

    printf '%s\n' "$backup_dir"
}

# 仅恢复本次安装/更新前备份的配置，不读取历史备份。
restore_user_xray_configs()
{
    local backup_dir="${1:-}"
    [ -z "$backup_dir" ] && return 0
    [ -d "$backup_dir" ] || return 1
    mkdir -p "$xray_config_dir" || return 1

    local file
    for file in "$backup_dir"/*.json; do
        [ -f "$file" ] || continue
        cp -p "$file" "$xray_config_dir/" || return 1
    done
    green "用户自定义配置已恢复，备份保留在: $backup_dir"
}

# 列出用户自定义的 Xray 配置文件
list_user_xray_configs()
{
    if [ ! -d "$xray_config_dir" ]; then
        return 0
    fi
    
    local user_files=$(ls "${xray_config_dir}"/*.json 2>/dev/null | grep -v -E "/(00|10|20|21|22|50|60|69)_")
    
    if [ -z "$user_files" ]; then
        return 0
    fi
    
    echo
    tyblue "检测到以下用户自定义配置文件:"
    for f in $user_files; do
        yellow "  - $(basename $f)"
    done
    echo
    return 1  # 返回1表示有用户配置
}

# 验证 Xray 配置是否正确
# 返回: 0=验证通过, 1=验证失败
xray_test_config()
{
    if [ ! -d "$xray_config_dir" ]; then
        red "Xray 配置目录不存在: $xray_config_dir"
        return 1
    fi
    
    if [ ! -f "/usr/local/bin/xray" ]; then
        yellow "Xray 未安装，跳过配置验证"
        return 0
    fi
    
    # 使用 xray -test 验证配置
    local test_output
    test_output=$(/usr/local/bin/xray run -confdir "$xray_config_dir" -test 2>&1)
    local test_result=$?
    
    if [ $test_result -eq 0 ]; then
        return 0
    else
        red "Xray 配置验证失败！"
        yellow "错误信息："
        echo "$test_output"
        return 1
    fi
}

# 安全重启 Xray（先验证配置再重启）
# 参数: $1 = "quiet" 时不输出成功信息
xray_safe_restart()
{
    local quiet_mode="${1:-}"
    
    # 如果 xray 没有运行，直接返回
    if ! systemctl -q is-active xray; then
        return 0
    fi
    
    # 验证配置
    if ! xray_test_config; then
        red "配置验证失败，取消重启 Xray"
        yellow "请检查配置文件: $xray_config_dir"
        yellow "可以运行: xray run -confdir $xray_config_dir -test 查看详细错误"
        return 1
    fi
    
    # 重启 xray
    systemctl restart xray
    sleep 1s
    
    if systemctl -q is-active xray; then
        [ "$quiet_mode" != "quiet" ] && green "Xray 重启成功！"
        return 0
    else
        red "Xray 重启失败！"
        yellow "请检查日志: journalctl -u xray -n 50"
        return 1
    fi
}

# Nginx 停止后 ExecStopPost 会删除运行目录，配置检查前需重新创建。
nginx_test_config()
{
    mkdir -p /dev/shm/nginx/tcmalloc || return 1
    chmod 711 /dev/shm/nginx || return 1
    chmod 0777 /dev/shm/nginx/tcmalloc || return 1
    "${nginx_prefix}/sbin/nginx" -t
}

# 安全重启 Xray 和 Nginx
xray_nginx_safe_restart()
{
    if ! nginx_test_config; then
        red "Nginx 配置验证失败，取消重启"
        return 1
    fi
    # 验证 xray 配置
    if ! xray_test_config; then
        red "Xray 配置验证失败，取消重启"
        return 1
    fi
    
    # 重启服务
    systemctl restart xray nginx
    sleep 1s
    
    local failed=0
    if ! systemctl -q is-active xray; then
        red "Xray 重启失败！"
        failed=1
    fi
    if ! systemctl -q is-active nginx; then
        red "Nginx 重启失败！"
        failed=1
    fi
    
    if [ $failed -eq 0 ]; then
        green "Xray 和 Nginx 重启成功！"
        return 0
    else
        yellow "请检查日志: journalctl -u xray -n 50"
        return 1
    fi
}


# 生成 REALITY Inbound 配置文件
generate_reality_inbound_file()
{
    cat > "$xray_config_inbound_reality" <<EOF
{
    "inbounds": [
        {
            "tag": "reality-in",
            "listen": "/dev/shm/xray/reality.sock,0666",
            "protocol": "vless",
            "settings": {
                "clients": [
                    {
                        "id": "$xid_1",
                        "flow": "xtls-rprx-vision",
                        "email": "reality@local"
                    }
                ],
                "decryption": "none",
                "fallbacks": [
                    {
                        "dest": "/dev/shm/nginx/trojan_web.sock",
                        "xver": 1
                    }
                ]
            },
            "streamSettings": {
                "network": "raw",
                "security": "reality",
                "realitySettings": {
                    "show": false,
                    "target": "/dev/shm/nginx/reality_web.sock",
                    "xver": 1,
                    "serverNames": [$(echo "$reality_server_names" | awk '{for(i=1;i<=NF;i++) printf "\"%s\"%s", $i, (i<NF?", ":"")}')],
                    "privateKey": "$reality_private_key",
                    "shortIds": [$(printf '%s\n' "$reality_short_ids" | awk '{for(i=1;i<=NF;i++) {printf "%s%s",sep,$i; sep=", "}}')]
                },
                "rawSettings": {
                    "acceptProxyProtocol": true
                }
            },
            "sniffing": {
                "enabled": true,
                "destOverride": ["http", "tls", "quic"],
                "routeOnly": true
            }
        }
    ]
}
EOF
}

# 生成 Trojan Inbound 配置文件
generate_trojan_inbound_file()
{
    cat > "$xray_config_inbound_trojan" <<EOF
{
    "inbounds": [
        {
            "tag": "trojan-in",
            "listen": "/dev/shm/xray/trojan.sock,0666",
            "protocol": "trojan",
            "settings": {
                "clients": [
                    {
                        "password": "$xid_2",
                        "email": "trojan@local"
                    }
                ],
                "fallbacks": [
                    {
                        "dest": "/dev/shm/nginx/trojan_web.sock",
                        "xver": 1
                    }
                ]
            },
            "streamSettings": {
                "network": "raw",
                "security": "tls",
                "tlsSettings": {
                    "certificates": [
                        {
                            "certificateFile": "${nginx_prefix}/certs/${true_domain_list[0]}.cer",
                            "keyFile": "${nginx_prefix}/certs/${true_domain_list[0]}.key"
                        }
                    ],
                    "minVersion": "1.2",
                    "cipherSuites": "TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256:TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256:TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256"
                },
                "rawSettings": {
                    "acceptProxyProtocol": true
                }
            },
            "sniffing": {
                "enabled": true,
                "destOverride": ["http", "tls", "quic"],
                "routeOnly": true
            }
        }
    ]
}
EOF
}

# 生成 XHTTP Inbound 配置文件
generate_xhttp_inbound_file()
{
    validate_xhttp_path "${path:-}" || return 1
    cat > "$xray_config_inbound_xhttp" <<EOF
{
    "inbounds": [
        {
            "tag": "xhttp-in",
            "listen": "/dev/shm/xray/xhttp.sock,0666",
            "protocol": "vless",
            "settings": {
                "clients": [
                    {
                        "id": "$xid_3",
                        "email": "xhttp@local"
                    }
                ],
                "decryption": "${xhttp_decryption:-none}"
            },
            "streamSettings": {
                "network": "xhttp",
                "xhttpSettings": {
                    "path": "$path",
                    "mode": "$xhttp_server_mode",
                    "extra": {
                      "xPaddingBytes": "$xhttp_padding",
                      "xPaddingObfsMode": true,
                      "xPaddingKey": "$xhttp_padding_key",
                      "xPaddingHeader": "$xhttp_padding_header",
                      "xPaddingPlacement": "$xhttp_padding_placement",
                      "xPaddingMethod": "$xhttp_padding_method",
                      "noGRPCHeader": $xhttp_grpc_header,
                      "noSSEHeader": $xhttp_sse_header,
                      "scStreamUpServerSecs": "$xhttp_streamup_keepalive",
                      "scMaxEachPostBytes": "$xhttp_sc_max_each_post",
                      "scMinPostsIntervalMs": "$xhttp_sc_min_posts_interval",
                      "xmux": {
                        "maxConcurrency": "$xhttp_xmux_max_concurrency",
                        "maxConnections": "$xhttp_xmux_max_connections",
                        "cMaxReuseTimes": "$xhttp_xmux_c_reuse_times",
                        "hMaxRequestTimes": "$xhttp_xmux_request_times",
                        "hMaxReusableSecs": "$xhttp_xmux_reusable_secs",
                        "hKeepAlivePeriod": $xhttp_xmux_h_keepalive
                      }
                    }
                },
                "sockopt": {
                    "trustedXForwardedFor": ["X-Xray-Trusted-Proxy"]
                }
            },
            "sniffing": {
                "enabled": true,
                "destOverride": ["http", "tls", "quic"],
                "routeOnly": true
            }
        }
    ]
}
EOF
}



init_web()
{
    safe_stop php-fpm
    safe_stop cloudreve
    if [ "${pretend_list[$1]}" == "1" ]; then
        if [ $cloudreve_is_installed -eq 1 ]; then
            systemctl start cloudreve
            systemctl enable cloudreve
            let_change_cloudreve_domain "$1"
        else
            install_init_cloudreve "$1"
        fi
        turn_on_off_php
    elif [ "${pretend_list[$1]}" == "2" ]; then
        if ! curl -o "${nginx_prefix}/html/nextcloud.tar.bz2" "${nextcloud_url}"; then
            red    "获取Nextcloud失败"
            yellow "按回车键继续或者按Ctrl+c终止"
            read -r -s -n 1 || true
        fi
        rm -rf "${nginx_prefix}/html/nextcloud"
        if ! tar -xjf "${nginx_prefix}/html/nextcloud.tar.bz2" -C "${nginx_prefix}/html"; then
            red    "解压 Nextcloud 失败"
            yellow "按回车键继续或者按Ctrl+c终止"
            read -r -s -n 1 || true
        fi
        rm -f "${nginx_prefix}/html/nextcloud.tar.bz2"
        rm -rf "${nginx_prefix}/html/${true_domain_list[$1]}"
        mv "${nginx_prefix}/html/nextcloud" "${nginx_prefix}/html/${true_domain_list[$1]}"
        chown -R www-data:www-data "${nginx_prefix}/html/${true_domain_list[$1]}"
        systemctl start php-fpm
        systemctl enable php-fpm
        let_init_nextcloud "$1"
        turn_on_off_cloudreve
    elif [ "${pretend_list[$1]}" == "4" ]; then
        mkdir "${nginx_prefix}/html/${true_domain_list[$1]}"
        turn_on_off_php
        turn_on_off_cloudreve
    else
        turn_on_off_php
        turn_on_off_cloudreve
    fi
}

#安装/更新Cloudreve
update_cloudreve()
{
    green "正在安装/更新Cloudreve。。。"
    local temp_cloudreve_status=0
    systemctl -q is-active cloudreve 2>/dev/null && temp_cloudreve_status=1 || true
    safe_stop cloudreve
    if ! wget -O "$cloudreve_prefix/cloudreve.tar.gz" "https://github.com/cloudreve/Cloudreve/releases/download/${cloudreve_version}/cloudreve_${cloudreve_version}_linux_${machine}.tar.gz"; then
        red "获取Cloudreve失败！！"
        yellow "按回车键继续或者按Ctrl+c终止"
        read -r -s -n 1 || true
    fi
    tar -zxf "$cloudreve_prefix/cloudreve.tar.gz" -C "$cloudreve_prefix" cloudreve
    rm -f "$cloudreve_prefix/cloudreve.tar.gz"
    chmod +x "$cloudreve_prefix/cloudreve"
cat > $cloudreve_prefix/conf.ini << EOF
[System]
Mode = master
Debug = false
[UnixSocket]
Listen = /dev/shm/cloudreve/cloudreve.sock
EOF
    rm -rf $cloudreve_service
cat > $cloudreve_service << EOF
[Unit]
Description=Cloudreve
Documentation=https://docs.cloudreve.org
After=network.target
After=mysqld.service
Wants=network.target

[Service]
WorkingDirectory=$cloudreve_prefix
ExecStartPre=/bin/rm -rf /dev/shm/cloudreve
ExecStartPre=/bin/mkdir /dev/shm/cloudreve
ExecStartPre=/bin/chmod 711 /dev/shm/cloudreve
ExecStart=$cloudreve_prefix/cloudreve
ExecStopPost=/bin/rm -rf /dev/shm/cloudreve
Restart=on-abnormal
RestartSec=5s
KillMode=mixed

StandardOutput=null
StandardError=syslog

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    if [ $temp_cloudreve_status -eq 1 ]; then
        systemctl start cloudreve
    fi
}
install_init_cloudreve()
{
    remove_cloudreve
    mkdir -p $cloudreve_prefix
    chmod 0700 $cloudreve_prefix
    update_cloudreve
    rm -rf /dev/shm/cloudreve
    local password=""
    # cloudreve 首次运行会生成初始管理员密码，之后作为服务常驻不退出，
    # 因此限时运行并把输出写入文件后再提取，避免命令替换一直等待
    local cloudreve_init_log="${cloudreve_prefix}/cloudreve_init.log"
    # cloudreve 的数据库/配置按当前目录解析，必须与 systemd 单元的 WorkingDirectory 一致，
    # 否则生成的初始密码属于另一个数据库，与随后启动的服务对不上
    ( cd "$cloudreve_prefix" && timeout -k 5 15 ./cloudreve ) > "$cloudreve_init_log" 2>&1 || true
    # 密码行形如 "... password: xxxx"，取冒号后的内容
    local password_line=""
    password_line="$(grep -i "password" "$cloudreve_init_log" 2>/dev/null | head -n 1 || true)"
    password="$(printf '%s' "$password_line" | sed 's/.*[Pp]assword[^:]*:[[:space:]]*//' | tr -d '\r' || true)"
    sleep 1s
    systemctl start cloudreve
    systemctl enable cloudreve
    tyblue "-------- 请打开\"https://${domain_list[$1]}\"进行Cloudreve初始化 -------"
    tyblue "  1. 登陆帐号"
    purple "    初始管理员账号：admin@cloudreve.org"
    if [ -n "$password" ]; then
        purple "    初始管理员密码：$password"
    else
        yellow "    未能自动获取初始管理员密码"
        tyblue "    可在登录页点击\"忘记密码\"重置，或执行 ${cloudreve_prefix}/cloudreve 查看"
    fi
    tyblue "  2. 右上角头像 -> 管理面板"
    tyblue "  3. 这时会弹出对话框 \"确定站点URL设置\" 选择 \"更改\""
    tyblue "  4. 左侧参数设置 -> 注册与登陆 -> 不允许新用户注册 -> 往下拉点击保存"
    sleep 15s
    echo -e "\\n\\n"
    tyblue "按两次回车键以继续。。。"
    read -r -s -n 1 || true
    read -r -s -n 1 || true
    cloudreve_is_installed=1
}

#初始化nextcloud 参数 1:域名在列表中的位置
let_init_nextcloud()
{
    echo -e "\\n\\n"
    yellow "请尽快打开\"https://${domain_list[$1]}\"进行Nextcloud初始化设置："
    tyblue " 1. 初始化管理员用户名和密码"
    tyblue " 2. 数据库类型选择SQLite"
    tyblue " 3. 不建议勾选\"安装推荐的应用\"，初始化完成后还能安装"
    sleep 15s
    echo -e "\\n\\n"
    tyblue "按两次回车键以继续。。。"
    read -r -s -n 1 || true
    read -r -s -n 1 || true
    echo
}


print_share_link()
{
    echo
    tyblue "==================== 分享链接 ===================="
    echo
    
    green  "============ VLESS-Vision-REALITY ============"
    tyblue "域名: ${domain_list[0]}"
    echo
    generate_vless_share_link 1
    echo
    
    green  "============ Trojan-TLS ============"
    tyblue "域名: ${domain_list[1]}"
    echo
    generate_trojan_share_link
    echo
    
    green  "============ VLESS-XHTTP-TLS ============"
    tyblue "域名: ${domain_list[2]}"
    echo
    generate_vless_share_link 3
    echo
    
    echo
    yellow "注意事项:"
    yellow "  1. 分享链接已按照标准草案生成"
    yellow "  2. 使用域名而非IP,支持CDN和证书验证"
    yellow "  3. Trojan 使用独立域名,采用传统 TLS"
    yellow "  4. 详细配置信息已保存到: ${nginx_prefix}/share_links.txt"
    echo
    
    # 保存分享链接
    save_share_links
    save_subscription_file
    
    # 询问是否生成二维码
    if ask_if "是否生成二维码?[y/n]"; then
        if ! command -v qrencode &> /dev/null; then
            yellow "qrencode 未安装,正在安装..."
            install_dependence qrencode
        fi
        generate_qrcode
    fi
}

print_config_info()
{
    echo -e "\\n\\n\\n"
    tyblue "==================== 配置信息 ===================="
    
    local main_domain="${true_domain_list[0]}"
    
    green "架构说明:"
    tyblue "  Nginx 前置 + Xray 后置 (SNI 分流)"
    tyblue "  443端口 → Nginx → 根据域名分流到不同协议"
    echo
    
    green "已安装协议:"
    tyblue "  1. REALITY: ${domain_list[0]}"
    purple "     特点: 无需证书,抗主动探测,直连使用"
    tyblue "  2. Trojan:  ${domain_list[1]}"
    purple "     特点: 传统协议,兼容性好,支持CDN"
    tyblue "  3. XHTTP:   ${domain_list[2]}"
    purple "     特点: 支持CDN中转,可隐藏真实IP"
    echo
    
    yellow "证书信息:"
    yellow "  类型: 泛域名证书"
    yellow "  覆盖: *.${main_domain} + ${main_domain}"
    yellow "  所有子域名共用同一张证书"
    echo
    
    yellow "DNS 配置说明:"
    yellow "  请在DNS提供商处添加以下 A 记录:"
    
    # 输出需要配置的域名(去重)
    local domains_to_config=()
    local i
    for i in "${!domain_list[@]}"; do
        local domain="${domain_list[$i]}"
        # 检查是否已经在列表中
        local found=0
        local j
        for j in "${domains_to_config[@]}"; do
            if [ "$j" == "$domain" ]; then
                found=1
                break
            fi
        done
        if [ $found -eq 0 ]; then
            domains_to_config+=("$domain")
        fi
    done
    
    for i in "${domains_to_config[@]}"; do
        yellow "    $i  →  A  →  YOUR_SERVER_IP"
    done
    
    yellow "  提示: XHTTP 域名可选 CNAME 到 CDN 以隐藏真实IP"
    echo
    
    # REALITY 详细配置
    echo
    tyblue "==================== REALITY 配置 ===================="
    tyblue " 协议: VLESS"
    tyblue " 传输: TCP (RAW)"
    tyblue " 安全: REALITY"
    tyblue " 域名: ${domain_list[0]}"
    tyblue " 端口: 443"
    tyblue " UUID: ${xid_1}"
    tyblue " Flow: xtls-rprx-vision"
    echo
    tyblue " REALITY 参数:"
    local first_short_id="${reality_short_ids%% *}"
    first_short_id="${first_short_id//\"/}"
    tyblue "   Password (pbk): ${reality_password}"
    tyblue "   ShortId   (sid): ${first_short_id}"
    tyblue "   ServerName(sni): ${reality_server_names}"
    tyblue "   Fingerprint(fp): chrome"
    echo
    
    # Trojan 详细配置
    echo
    tyblue "==================== Trojan 配置 ===================="
    tyblue " 协议: Trojan"
    tyblue " 传输: TCP"
    tyblue " 安全: TLS"
    tyblue " 域名: ${domain_list[1]}"
    tyblue " 端口: 443"
    tyblue " 密码: ${xid_2}"
    tyblue " SNI:  ${domain_list[1]}"
    echo
    
    # XHTTP 详细配置
    echo
    tyblue "==================== XHTTP 配置 ===================="
    tyblue " 协议: VLESS"
    tyblue " 传输: XHTTP"
    tyblue " 安全: TLS"
    tyblue " VLESS加密: 默认启用 (mlkem768x25519plus + 0-RTT)"
    tyblue " 加密密钥(encryption): ${xhttp_encryption}"
    tyblue " 域名: ${domain_list[2]}"
    tyblue " 端口: 443"
    tyblue " UUID: ${xid_3}"
    tyblue " Path: ${path}"
    if [ -n "${xhttp_cdn_domain:-}" ]; then
        tyblue " 优选域名: ${xhttp_cdn_domain}"
        purple "   (客户端连接此地址，SNI/Host 仍用真实域名)"
    fi
    echo
    yellow " XHTTP 使用提示:"
    yellow "   1. CDN 中转: 推荐使用 Cloudflare, 并在 CF 面板开启 'gRPC' 支持"
    yellow "   2. 穿透模式: 若无法通过 CDN, 尝试将 mode 改为 'packet-up'"
    yellow "   3. QUIC 支持: 客户端 alpn 选 'h3' 可启用 QUIC (H3 模式)"
    echo
    
    # 伪装网站信息
    echo
    tyblue "==================== 伪装网站 ===================="
    if [ "${pretend_list[0]}" == "1" ]; then
        tyblue " 类型: Cloudreve 个人网盘"
        tyblue " 访问: https://${domain_list[2]}"
    elif [ "${pretend_list[0]}" == "2" ]; then
        tyblue " 类型: Nextcloud 个人网盘"
        tyblue " 访问: https://${domain_list[2]}"
    elif [ "${pretend_list[0]}" == "3" ]; then
        tyblue " 类型: 403 页面"
    elif [ "${pretend_list[0]}" == "4" ]; then
        tyblue " 类型: 自定义静态网站"
        tyblue " 目录: ${nginx_prefix}/html/${true_domain_list[0]}"
    else
        tyblue " 类型: 反向代理"
        tyblue " 目标: ${pretend_list[0]}"
    fi
    echo
    
    # 保存分享链接和订阅
    save_share_links
    save_subscription_file
    
    echo
    tyblue "==================== 客户端配置 ===================="
    if ask_if "是否生成分享链接和二维码?[y/n]"; then
        print_share_link
    else
        yellow "分享链接已保存到: ${nginx_prefix}/share_links.txt"
        yellow "订阅链接已生成,详见上方输出"
    fi
    
    echo
    tyblue " 脚本最后更新时间: 2025.1.4"
    tyblue " 项目地址: https://github.com/ywm/Xray-script"
    echo
    red    " 此脚本仅供交流学习使用,请勿使用此脚本行违法之事。"
    echo
}



generate_trojan_share_link()
{
  # Trojan 标准格式: trojan://password@host:port?参数#描述
    
    # Trojan 固定在索引 1
    local trojan_domain="${domain_list[1]}"
    
    # 构建链接
    local link="trojan://${xid_2}@${trojan_domain}:443"
    
    # 必需参数
    link+="?type=tcp"                    # 传输方式
    link+="&security=tls"                # 底层安全
    link+="&sni=${trojan_domain}"        # SNI
    
    # 可选参数 (推荐添加)
    link+="&allowInsecure=0"             # 不允许不安全连接
    link+="&fp=chrome"                   # 指纹
    
    # 描述文字
    link+="#Trojan-TLS"
    
    echo "$link"
}

install_update_xray_tls_web()
{
    in_install_update_xray_tls_web=1
    
    # 自动备份本次操作前的自定义配置，生成默认配置后恢复。
    local user_config_backup
    if ! user_config_backup=$(backup_user_xray_configs); then
        red "用户自定义配置备份失败，取消安装/更新"
        return 1
    fi
    if [ -n "$user_config_backup" ]; then
        yellow "重新安装/更新会保留用户自定义配置文件，不再需要的文件请自行删除"
        yellow "脚本管理的配置文件（编号 00/10/20/21/22/50/60/69）将被重新生成"
    fi
    
    check_nginx_installed_system
    [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
    check_SELinux
    check_important_dependence_installed iproute2 iproute
    check_port
    check_important_dependence_installed tzdata tzdata
    get_system_info
    check_important_dependence_installed ca-certificates ca-certificates
    check_important_dependence_installed wget wget
    check_important_dependence_installed "procps" "procps-ng"
    install_epel
    install_common_tools
    ask_update_script
    check_ssh_timeout
    uninstall_firewall
    doupdate
    enter_temp_dir
    install_bbr
    $apt_no_install_recommends -y -f install

    # 读取信息
    if [[ $update -eq 0 ]]; then
        readDomain
        # 先安装 xray 再生成 REALITY 配置
        install_update_xray || return 1
        readRealityConfig
        path="/$(head -c 20 /dev/urandom | md5sum | head -c 10)"
        xid_1="$(cat /proc/sys/kernel/random/uuid)"
        xid_2="$(cat /proc/sys/kernel/random/uuid)"
        xid_3="$(cat /proc/sys/kernel/random/uuid)"
    else
        get_config_info
    fi

    # 判断是否需要 PHP
    local install_php=0
    if [[ $update -eq 0 ]]; then
        [ "${pretend_list[0]}" == "2" ] && install_php=1
    else
        install_php=$php_is_installed
    fi
    
    local use_existed_php=0
    if [ $install_php -eq 1 ]; then
        if [[ $update -eq 1 ]]; then
            if check_php_update; then
                ask_if "检测到php有新版本，是否更新?[y/n]" || use_existed_php=1
            else
                green "php已经是最新版本，不更新"
                use_existed_php=1
            fi
        elif [[ $php_is_installed -eq 1 ]]; then
            tyblue "---------------检测到php已存在---------------"
            tyblue " 1. 使用现有php"
            tyblue " 2. 卸载现有php并重新编译安装"
            echo
            local choice=""
            while [ "$choice" != "1" ] && [ "$choice" != "2" ]
            do
                read -p "您的选择是：" choice
            done
            [[ $choice -eq 1 ]] && use_existed_php=1
        fi
    fi

    local use_existed_nginx=0
    if [[ $update -eq 1 ]]; then
        if check_nginx_update; then
            ask_if "检测到Nginx有新版本，是否更新?[y/n]" || use_existed_nginx=1
        else
            green "Nginx已经是最新版本，不更新"
            use_existed_nginx=1
        fi
    elif [[ $nginx_is_installed -eq 1 ]]; then
        tyblue "---------------检测到Nginx已存在---------------"
        tyblue " 1. 使用现有Nginx"
        tyblue " 2. 卸载现有Nginx并重新编译安装"
        echo
        local choice=""
        while [ "$choice" != "1" ] && [ "$choice" != "2" ]
        do
            read -p "您的选择是：" choice
        done
        [[ $choice -eq 1 ]] && use_existed_nginx=1
    fi

    local temp_remove_cloudreve=1
    if [[ $update -eq 0 ]] && [ "${pretend_list[0]}" == "1" ] && [ $cloudreve_is_installed -eq 1 ]; then
        tyblue "----------------- Cloudreve已存在 -----------------"
        tyblue " 1. 使用现有Cloudreve"
        tyblue " 2. 卸载并重新安装"
        echo
        red    "警告：卸载Cloudreve将删除网盘中所有文件和用户信息"
        local choice=""
        while [ "$choice" != "1" ] && [ "$choice" != "2" ]
        do
            read -p "您的选择是：" choice
        done
        [[ $choice -eq 1 ]] && temp_remove_cloudreve=0
    fi

    if [[ $update -eq 0 ]]; then
        green "即将开始安装Xray-REALITY+Web (三协议模式)，可能需要10-20分钟..."
        sleep 3s
    fi

    [ $use_existed_nginx -eq 0 ] && install_nginx_compile_toolchains
    install_nginx_dependence
    if [ $install_php -eq 1 ]; then
        [ $use_existed_php -eq 0 ] && install_php_compile_toolchains
        install_php_dependence
    fi
    
    install_acme_dependence
    if [[ $update -eq 0 ]]; then
        install_web_dependence ""
    else
        [ $cloudreve_is_installed -eq 1 ] && install_web_dependence "1"
    fi
    $apt clean
    $dnf clean all

    # 编译安装 PHP
    if [ $install_php -eq 1 ]; then
        if [ $use_existed_php -eq 0 ]; then
            compile_php
            remove_php
            install_php_part1
        else
            safe_stop php-fpm
            safe_disable php-fpm
        fi
        install_php_part2
        [[ $update -eq 1 ]] && turn_on_off_php
    fi

    # 编译安装 Nginx
    if [ $use_existed_nginx -eq 0 ]; then
        compile_nginx
        [[ $update -eq 1 ]] && backup_domains_web
        
        # 备份证书
        if [ -d "${nginx_prefix}/certs" ]; then
            green "备份现有证书..."
            mkdir -p "${temp_dir}/certs_backup"
            cp -r "${nginx_prefix}/certs/"* "${temp_dir}/certs_backup/" 2>/dev/null
        fi

        remove_nginx
        install_nginx_part1
    else
        safe_stop nginx
        safe_disable nginx
        rm -rf ${nginx_prefix}/conf.d
        rm -rf ${nginx_prefix}/html/issue_certs
        rm -rf ${nginx_prefix}/conf/issue_certs.conf
        cp ${nginx_prefix}/conf/nginx.conf.default ${nginx_prefix}/conf/nginx.conf
    fi
    install_nginx_part2
    
    # 恢复证书
    if [ $use_existed_nginx -eq 0 ] && [ -d "${temp_dir}/certs_backup" ]; then
        green "恢复备份的证书..."
        mkdir -p "${nginx_prefix}/certs"
        cp -r "${temp_dir}/certs_backup/"* "${nginx_prefix}/certs/" 2>/dev/null
    fi

    if [[ $update -eq 1 ]] && [ $use_existed_nginx -eq 0 ]; then
        restore_domains_web
    fi

    # 安装/更新 Xray (如果还没安装)
    if [[ $update -eq 1 ]] || [ $xray_is_installed -eq 0 ]; then
        # 直接更新，避免卸载时清除配置目录和已有密钥。
        install_update_xray || return 1
    fi

    # VLESS Encryption (enc) 密钥对处理
    mkdir -p /usr/local/etc/xray
    if [ -z "$xhttp_encryption" ] || [ -z "$xhttp_decryption" ]; then
        # 缺少密钥时（包括首次安装），使用新安装的 xray 生成密钥对并写入 JSON 文件
        local temp_keys vlessenc_section=""
        temp_keys=$(/usr/local/bin/xray vlessenc 2>/dev/null || true)
        if echo "$temp_keys" | grep -q 'ML-KEM-768'; then
            vlessenc_section="$(echo "$temp_keys" | sed -n '/ML-KEM-768/,/^$/p')"
        elif echo "$temp_keys" | grep -q 'X25519'; then
            vlessenc_section="$(echo "$temp_keys" | sed -n '/X25519/,/^$/p')"
        fi
        if [ -n "$vlessenc_section" ]; then
            xhttp_encryption="$(echo "$vlessenc_section" | grep '"encryption"' | head -n 1 | cut -d : -f 2 | cut -d \" -f 2 | tr -d '[:space:]' || true)"
            xhttp_decryption="$(echo "$vlessenc_section" | grep '"decryption"' | head -n 1 | cut -d : -f 2 | cut -d \" -f 2 | tr -d '[:space:]' || true)"
            if [ -n "$xhttp_encryption" ] && [ -n "$xhttp_decryption" ]; then
                cat > /usr/local/etc/xray/vlessenc_keys.json <<EOF
{
  "encryption": "$xhttp_encryption",
  "decryption": "$xhttp_decryption"
}
EOF
            fi
        fi
    else
        # 升级且已存在密钥时，将之前载入的密钥重新写入文件。
        cat > /usr/local/etc/xray/vlessenc_keys.json <<EOF
{
  "encryption": "$xhttp_encryption",
  "decryption": "$xhttp_decryption"
}
EOF
    fi

    # 证书申请
    if [[ $update -eq 0 ]]; then
        # 备份有效的证书申请信息（避免清理 acme.sh 时丢失）
        local acme_backup_dir="${temp_dir}/acme_backup"
        local acme_main_domain="${true_domain_list[0]}"
        local acme_cert_dir="$HOME/.acme.sh/${acme_main_domain}_ecc"
        local acme_cert_file="${nginx_prefix}/certs/${acme_main_domain}.cer"

        if [ -d "$acme_cert_dir" ] && [ -f "$acme_cert_file" ] && check_cert_valid "$acme_cert_file" 15 1; then
            green "备份有效的证书申请信息..."
            mkdir -p "$acme_backup_dir"
            cp -r "$acme_cert_dir" "$acme_backup_dir/"
            # 同时备份 account.conf 中的 CF 凭据
            [ -f "$HOME/.acme.sh/account.conf" ] && cp "$HOME/.acme.sh/account.conf" "$acme_backup_dir/"
        fi

        [ -e $HOME/.acme.sh/acme.sh ] && $HOME/.acme.sh/acme.sh --uninstall
        rm -rf $HOME/.acme.sh
        curl https://get.acme.sh | sh || { red "acme.sh 安装失败，请检查网络连接"; exit 1; }
        $HOME/.acme.sh/acme.sh --register-account -ak ec-384 --server zerossl -m "my@example.com"

        # 恢复证书申请信息
        if [ -d "$acme_backup_dir" ]; then
            green "恢复证书申请信息..."
            mkdir -p "$HOME/.acme.sh"
            [ -d "$acme_backup_dir/${acme_main_domain}_ecc" ] && cp -r "$acme_backup_dir/${acme_main_domain}_ecc" "$HOME/.acme.sh/"
            # 从备份的 account.conf 提取 CF 凭据写入新注册的 account.conf（不覆盖）
            if [ -f "$acme_backup_dir/account.conf" ]; then
                local saved_cf_email saved_cf_key
                saved_cf_email=$(grep -oP "(?<=SAVED_CF_Email=)\S+" "$acme_backup_dir/account.conf" | tr -d "'\"" || true)
                saved_cf_key=$(grep -oP "(?<=SAVED_CF_Key=)\S+" "$acme_backup_dir/account.conf" | tr -d "'\"" || true)
                if [ -n "$saved_cf_email" ] && [ -n "$saved_cf_key" ]; then
                    write_cf_to_acme_account_conf "$saved_cf_email" "$saved_cf_key" \
                        || printf '[WARN] 恢复 Cloudflare 凭据到 acme.sh 失败，自动续期可能需要重新配置\n' >&2
                fi
            else
                # 如果没有备份的 account.conf，从 cf_api.conf 同步 CF 凭据
                read_cf_api
            fi
            chmod 600 "$HOME/.acme.sh/account.conf" 2>/dev/null || true
        fi
    fi
    $HOME/.acme.sh/acme.sh --upgrade --auto-upgrade
    get_cert
    
    # 配置 Nginx 和 Xray
    config_nginx
    config_xray
    if ! restore_user_xray_configs "$user_config_backup"; then
        red "用户自定义配置恢复失败，取消重启；备份位于: $user_config_backup"
        return 1
    fi
    sleep 2s
    safe_stop cloudreve
    
    # 验证并重启
    if ! nginx_test_config; then
        red "Nginx 配置验证失败，取消重启"
        return 1
    fi
    if ! xray_test_config; then
        red "Xray 配置验证失败！"
        yellow "请检查配置文件: $xray_config_dir"
        return 1
    else
        systemctl restart xray nginx
    fi
    
    if [[ $update -eq 0 ]]; then
        [ "${pretend_list[0]}" == "1" ] && [ $temp_remove_cloudreve -eq 1 ] && remove_cloudreve
        init_web 0
        green "-------------------安装完成-------------------"
        print_config_info
    else
        [ $cloudreve_is_installed -eq 1 ] && update_cloudreve
        turn_on_off_cloudreve
        green "-------------------更新完成-------------------"
    fi
    
    cd /
    rm -rf "$temp_dir"
    in_install_update_xray_tls_web=0
}

#主菜单函数
full_install_php()
{
    green "开始安装/更新php。。。"
    sleep 3s
    install_php_compile_toolchains
    install_php_dependence
    enter_temp_dir
    compile_php
    remove_php
    install_php_part1
    install_php_part2
    cd /
    rm -rf "$temp_dir"
}
#安装/检查更新/更新php
install_check_update_update_php()
{
    [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
    check_SELinux
    check_important_dependence_installed tzdata tzdata
    get_system_info
    if (([ $release == "centos" ] || [[ "$release" == "centos-stream" ]] || [[ "$release" == "oracle" ]]) && ! version_ge "$systemVersion" "8" ) || ([ $release == "rhel" ] && ! version_ge "$systemVersion" "8") || ([ $release == "fedora" ] && ! version_ge "$systemVersion" "30") || ([[ "$release" == "ubuntu" ]] && ! version_ge "$systemVersion" "20.04") || ([[ "$release" == "debian" ]] && ! version_ge "$systemVersion" "11"); then
        red "系统版本过低，无法安装php！"
        echo
        tyblue "安装Nextcloud需要安装php"
        yellow "仅支持在以下版本系统下安装php："
        yellow " 1. Ubuntu 20.04+"
        yellow " 2. Debian 11+"
        yellow " 3. 其他以 Debian 11+ 为基的系统"
        yellow " 4. Red Hat Enterprise Linux 8+"
        yellow " 5. CentOS 8+"
        yellow " 6. Fedora 30+"
        yellow " 7. Oracle Linux 8+"
        yellow " 8. 其他以 Red Hat 8+ 为基的系统"
        return 1
    elif [[ "$release" == "other-debian" ]] || [ $release == "other-redhat" ]; then
        yellow "未知的系统，可能导致php安装失败！"
        echo
        tyblue "安装Nextcloud需要安装php"
        yellow "仅支持在以下版本系统下安装php："
        yellow " 1. Ubuntu 20.04+"
        yellow " 2. Debian 11+"
        yellow " 3. 其他以 Debian 11+ 为基的系统"
        yellow " 4. Red Hat Enterprise Linux 8+"
        yellow " 5. CentOS 8+"
        yellow " 6. Fedora 30+"
        yellow " 7. Oracle Linux 8+"
        yellow " 8. 其他以 Red Hat 8+ 为基的系统"
        ask_if "确定选择吗？[y/n]" || return 0
    elif [ $release == "deepin" ]; then
        red "php暂不支持deepin，请选择其他系统"
        return 1
    fi
    check_important_dependence_installed ca-certificates ca-certificates
    check_important_dependence_installed wget wget
    check_important_dependence_installed "procps" "procps-ng"
    install_epel
    local php_status=0
    if [[ $php_is_installed -eq 1 ]]; then
        ask_update_script_force
        if check_php_update; then
            green "php有新版本"
            ask_if "是否更新？[y/n]" || return 0
        else
            green "php已是最新版本"
            return 0
        fi
        systemctl -q is-active php-fpm 2>/dev/null && php_status=1 || true
    else
        ask_update_script
        tyblue "安装php用于运行nextcloud网盘"
        yellow "编译&&安装php可能需要消耗15-60分钟"
        yellow "且php将占用一定系统资源，不建议内存<512M的机器使用"
        ask_if "是否继续？[y/n]" || return 0
    fi
    check_ssh_timeout
    get_config_info
    full_install_php
    turn_on_off_php
    if [ $php_status -eq 1 ]; then
        systemctl start php-fpm
    else
        safe_stop php-fpm
    fi
    green "安装/更新完成！"
}
check_update_update_nginx()
{
    check_nginx_installed_system
    [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
    check_SELinux
    check_important_dependence_installed tzdata tzdata
    get_system_info
    check_important_dependence_installed ca-certificates ca-certificates
    check_important_dependence_installed wget wget
    check_important_dependence_installed "procps" "procps-ng"
    install_epel
    ask_update_script_force
    if check_nginx_update; then
        green "Nginx有新版本"
        ask_if "是否更新？[y/n]" || return 0
    else
        green "Nginx已是最新版本"
        return 0
    fi
    check_ssh_timeout
    # 重新检查安装状态（因为脚本可能被更新重新加载）
    [ -e $nginx_config ] && nginx_is_installed=1 || nginx_is_installed=0
    [ -e /usr/local/bin/xray ] && xray_is_installed=1 || xray_is_installed=0
    ([ $xray_is_installed -eq 1 ] && [[ $nginx_is_installed -eq 1 ]]) && is_installed=1 || is_installed=0
    get_config_info
    local nginx_status=0
    local xray_status=0
    systemctl -q is-active nginx 2>/dev/null && nginx_status=1 || true
    systemctl -q is-active xray 2>/dev/null && xray_status=1 || true
    install_nginx_compile_toolchains
    install_nginx_dependence
    enter_temp_dir
    compile_nginx
    backup_domains_web
    remove_nginx
    install_nginx_part1
    install_nginx_part2
    if ! config_nginx; then
        red "nginx 配置生成失败，更新中止"
        return 1
    fi
    restore_domains_web
    get_all_certs
    if [ $nginx_status -eq 1 ]; then
        systemctl restart nginx
    else
        safe_stop nginx
    fi
    if [ $xray_status -eq 1 ]; then
        # 验证配置后再重启
        if xray_test_config; then
            systemctl restart xray
        else
            red "Xray 配置验证失败，请手动检查配置"
        fi
    else
        safe_stop xray
    fi
    cd /
    rm -rf "$temp_dir"
    green "更新完成！"
}
restart_xray_tls_web()
{
    get_config_info
    
    # 先验证 Xray 配置
    if ! xray_test_config; then
        red "Xray 配置验证失败，取消重启"
        yellow "请检查配置文件后重试"
        return 1
    fi
    
    systemctl restart xray nginx
    safe_stop php-fpm cloudreve
    turn_on_off_php
    turn_on_off_cloudreve
    sleep 1s
    if ! systemctl -q is-active xray; then
        red "Xray启动失败！！"
        yellow "请检查日志: journalctl -u xray -n 50"
    elif ! systemctl -q is-active nginx; then
        red "Nginx启动失败！！"
    elif check_need_php && ! systemctl -q is-active php-fpm; then
        red "php启动失败！！"
    elif check_need_cloudreve && ! systemctl -q is-active cloudreve; then
        red "Cloudreve启动失败！！"
    else
        green "重启/启动成功！！"
    fi
}



reinit_domain()
{
    [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
    check_important_dependence_installed iproute2 iproute
    check_port
    check_important_dependence_installed tzdata tzdata
    get_system_info
    check_important_dependence_installed ca-certificates ca-certificates
    check_important_dependence_installed wget wget
    install_acme_dependence
    ask_update_script
    
    echo -e "\\n\\n"
    red    "==================== 警告 ===================="
    yellow "重置域名将执行以下操作："
    yellow "  1. 删除所有现有域名配置"
    yellow "  2. 删除所有证书（包括泛域名证书）"
    yellow "  3. 删除所有伪装网站数据"
    yellow "  4. 重新配置三个协议的域名"
    yellow "  5. 重新申请泛域名证书"
    echo
    red    "此操作不可逆！"
    echo
    
    ask_if "确定要继续？[y/n]" || return 0
    
    get_config_info
    
    # 读取新域名配置
    readDomain
    
    # 确保 xray 已安装（用于生成 REALITY 密钥）
    if [ ! -f "/usr/local/bin/xray" ]; then
        yellow "检测到 xray 未安装，将先安装 xray..."
        install_update_xray
    fi
    
    # 生成新的 REALITY 配置
    readRealityConfig
    
    # 生成新的 UUID 和 path
    path="/$(head -c 20 /dev/urandom | md5sum | head -c 10)"
    xid_1="$(cat /proc/sys/kernel/random/uuid)"
    xid_2="$(cat /proc/sys/kernel/random/uuid)"
    xid_3="$(cat /proc/sys/kernel/random/uuid)"
    
    # 检查是否需要安装 PHP
    if [ "${pretend_list[0]}" == "2" ] && [[ $php_is_installed -eq 0 ]]; then
        check_SELinux
        check_important_dependence_installed "procps" "procps-ng"
        install_epel
        install_web_dependence "2"
        in_install_update_xray_tls_web=1
        check_ssh_timeout
        in_install_update_xray_tls_web=0
        full_install_php
    else
        [ "${pretend_list[0]}" == "1" ] && check_SELinux
        install_web_dependence "${pretend_list[0]}"
    fi
    
    green "正在重置域名配置..."
    echo
    
    # 停止所有服务
    safe_stop xray nginx php-fpm cloudreve
    safe_disable php-fpm cloudreve
    
    # 清理旧配置
    green "清理旧域名配置..."
    local i
    for i in ${true_domain_list[@]:-}
    do
        rm -rf "${nginx_prefix}/html/${i}" 2>/dev/null
    done
    
    # 清理旧证书和 acme.sh
    green "清理旧证书..."
    rm -rf "${nginx_prefix}/certs"
    mkdir -p "${nginx_prefix}/certs"
    
    $HOME/.acme.sh/acme.sh --uninstall 2>/dev/null
    rm -rf $HOME/.acme.sh
    
    # 重新安装 acme.sh
    green "重新安装 acme.sh..."
    curl https://get.acme.sh | sh
    $HOME/.acme.sh/acme.sh --register-account -ak ec-384 --server zerossl -m "my@example.com"
    $HOME/.acme.sh/acme.sh --upgrade --auto-upgrade
    
    # 申请新证书
    green "申请泛域名证书..."
    if ! get_cert; then
        red "证书申请失败！"
        yellow "请检查："
        yellow "  1. 域名是否正确解析到本服务器"
        yellow "  2. Cloudflare API 凭据是否正确"
        yellow "  3. 网络连接是否正常"
        echo
        yellow "按回车键继续配置（将使用自签名证书）..."
        read -r -s -n 1 || true
    fi
    
    # 重新生成配置
    green "生成新配置..."
    config_nginx
    config_xray
    
    sleep 2s
    
    # 启动服务
    green "启动服务..."
    xray_nginx_safe_restart
    
    # 初始化伪装网站
    init_web 0
    
    echo
    green "==================== 域名重置完成 ===================="
    echo
    sleep 1s
    
    print_config_info
}




add_domain()
{
    [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
    check_important_dependence_installed iproute2 iproute
    check_port
    check_important_dependence_installed tzdata tzdata
    get_system_info
    check_important_dependence_installed ca-certificates ca-certificates
    check_important_dependence_installed wget wget
    ask_update_script
    get_config_info
    local need_cloudreve=0
    check_need_cloudreve && need_cloudreve=1
    readDomain
    local i
    for ((i=${#domain_list[@]}-1; i!=0;))
    do
        ((i--)) || true
        if [ "${domain_list[-1]}" == "${domain_list[$i]}" ] || [ "${domain_list[-1]}" == "${true_domain_list[$i]}" ] || [ "${true_domain_list[-1]}" == "${domain_list[$i]}" ] || [ "${true_domain_list[-1]}" == "${true_domain_list[$i]}" ]; then
            red "域名已存在！"
            return 1
        fi
    done
    if [ "${pretend_list[-1]}" == "1" ] && [ $need_cloudreve -eq 1 ]; then
        yellow "Cloudreve只能用于一个域名！！"
        tyblue "Nextcloud可以用于多个域名"
        return 1
    fi
    if [ "${pretend_list[-1]}" == "2" ] && [[ $php_is_installed -eq 0 ]]; then
        check_SELinux
        check_important_dependence_installed "procps" "procps-ng"
        install_epel
        install_web_dependence "${pretend_list[-1]}"
        in_install_update_xray_tls_web=1
        check_ssh_timeout
        in_install_update_xray_tls_web=0
        full_install_php
    else
        [ "${pretend_list[-1]}" == "1" ] && check_SELinux
        install_web_dependence "${pretend_list[-1]}"
    fi
    if ! get_cert "-1"; then
        sleep 2s
        xray_test_config && systemctl restart xray nginx
        red "申请证书失败！！"
        red "域名添加失败"
        return 1
    fi
    config_nginx
    config_xray
    sleep 2s
    safe_stop php-fpm cloudreve
    xray_nginx_safe_restart
    init_web "-1"
    green "域名添加完成！！"
    print_config_info
}
delete_domain()
{
    get_config_info
    if [ ${#domain_list[@]} -le 1 ]; then
        red "只有一个域名"
        return 1
    fi
    local i
    tyblue "-----------------------请选择要删除的域名-----------------------"
    for i in "${!domain_list[@]}"
    do
        if [ ${domain_config_list[$i]} -eq 1 ]; then
            tyblue " $((i+1)). ${domain_list[$i]} ${true_domain_list[$i]}"
        else
            tyblue " $((i+1)). ${domain_list[$i]}"
        fi
    done
    yellow " 0. 不删除"
    local delete=""
    while ! [[ "$delete" =~ ^([1-9][0-9]*|0)$ ]] || [ $delete -gt ${#domain_list[@]} ]
    do
        read -p "你的选择是：" delete
    done
    [ $delete -eq 0 ] && return 0
    ((delete--)) || true
    if [ "${pretend_list[$delete]}" == "2" ]; then
        red "警告：此操作可能导致该域名下的Nextcloud网盘数据被删除"
        ask_if "是否要继续？[y/n]" || return 0
    fi
    $HOME/.acme.sh/acme.sh --remove --domain ${true_domain_list[$delete]} --ecc
    rm -rf $HOME/.acme.sh/${true_domain_list[$delete]}_ecc
    rm -rf "${nginx_prefix}/certs/${true_domain_list[$delete]}.key" "${nginx_prefix}/certs/${true_domain_list[$delete]}.cer"
    rm -rf ${nginx_prefix}/html/${true_domain_list[$delete]}
    unset 'domain_list[$delete]'
    unset 'true_domain_list[$delete]'
    unset 'domain_config_list[$delete]'
    unset 'pretend_list[$delete]'
    domain_list=(${domain_list[@]:-})
    true_domain_list=(${true_domain_list[@]:-})
    domain_config_list=(${domain_config_list[@]:-})
    pretend_list=(${pretend_list[@]:-})
    config_nginx
    config_xray
    xray_nginx_safe_restart
    turn_on_off_php
    turn_on_off_cloudreve
    green "域名删除完成！！"
    print_config_info
}
change_pretend()
{
    [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
    check_important_dependence_installed tzdata tzdata
    get_system_info
    check_important_dependence_installed ca-certificates ca-certificates
    check_important_dependence_installed wget wget
    ask_update_script
    get_config_info
    local change=""
    if [ ${#domain_list[@]} -eq 1 ]; then
        change=0
    else
        local i
        tyblue "-----------------------请选择要修改伪装类型的域名-----------------------"
        for i in "${!domain_list[@]}"
        do
            if [ ${domain_config_list[$i]} -eq 1 ]; then
                tyblue " $((i+1)). ${domain_list[$i]} ${true_domain_list[$i]}"
            else
                tyblue " $((i+1)). ${domain_list[$i]}"
            fi
        done
        yellow " 0. 不修改"
        while ! [[ "$change" =~ ^([1-9][0-9]*|0)$ ]] || [ $change -gt ${#domain_list[@]} ]
        do
            read -p "你的选择是：" change
        done
        [ $change -eq 0 ] && return 0
        ((change--)) || true
    fi
    local pretend
    readPretend "${true_domain_list[$change]}"
    if [ "${pretend_list[$change]}" == "$pretend" ]; then
        yellow "伪装类型没有变化"
        return 1
    fi
    if [ "${pretend_list[$change]}" == "2" ]; then
        red "警告：此操作可能导致该域名下的Nextcloud网盘数据被删除"
        ask_if "是否要继续？[y/n]" || return 0
    fi
    local need_cloudreve=0
    check_need_cloudreve && need_cloudreve=1
    pretend_list[$change]="$pretend"
    if [ "$pretend" == "1" ] && [ $need_cloudreve -eq 1 ]; then
        yellow "Cloudreve只能用于一个域名！！"
        tyblue "Nextcloud可以用于多个域名"
        return 1
    fi
    if [ "$pretend" == "2" ] && [[ $php_is_installed -eq 0 ]]; then
        check_SELinux
        check_important_dependence_installed "procps" "procps-ng"
        install_epel
        install_web_dependence "$pretend"
        in_install_update_xray_tls_web=1
        check_ssh_timeout
        in_install_update_xray_tls_web=0
        full_install_php
    else
        [ "$pretend" == "1" ] && check_SELinux
        install_web_dependence "$pretend"
    fi
    config_nginx || return 1
    generate_xhttp_inbound_file || return 1
    safe_stop php-fpm cloudreve
    xray_nginx_safe_restart || return 1
    init_web "$change"
    green "修改完成！"
}
reinstall_cloudreve()
{
    get_config_info
    check_need_cloudreve || { red "Cloudreve目前没有绑定域名"; return 1; }
    red "重新安装Cloudreve将删除所有的网盘文件以及帐户信息，并重置管理员密码"
    ask_if "确定要继续吗？[y/n]" || return 0
    [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
    check_SELinux
    check_important_dependence_installed ca-certificates ca-certificates
    check_important_dependence_installed wget wget
    ask_update_script
    install_web_dependence "1"
    enter_temp_dir
    local i
    for i in "${!pretend_list[@]}"
    do
        if [ "${pretend_list[$i]}" == "1" ]; then
            install_init_cloudreve "$i"
            break
        fi
    done
    cd /
    rm -rf "$temp_dir"
    green "重装完成！"
}
change_xray_protocol()
{
    get_config_info
    
    echo -e "\n\n\n"
    tyblue "==================== 修改协议配置 ===================="
    yellow "当前已配置三个协议:"
    yellow "  1. REALITY (${domain_list[0]})"
    yellow "  2. Trojan  (${domain_list[1]})"
    yellow "  3. XHTTP   (${domain_list[2]})"
    echo
    
    tyblue "可修改选项:"
    tyblue " 1. 重新生成 UUID/密码"
    tyblue " 2. 修改 REALITY 配置"
    tyblue " 3. 修改 XHTTP Path"
    yellow " 0. 返回"
    echo
    
    local choice=""
    while [[ ! "$choice" =~ ^(0|[1-3])$ ]]
    do
        read -p "您的选择是:" choice
    done
    
    case $choice in
        0)
            return 0
            ;;
        1)
            change_xray_id
            return
            ;;
        2)
            change_reality_config
            return
            ;;
        3)
            change_xray_path
            return
            ;;
    esac
}


change_xray_id()
{
    get_config_info
    
    echo -e "\\n\\n"
    tyblue "-------------请选择要修改的协议-------------"
    tyblue " 1. REALITY 的 UUID"
    tyblue " 2. Trojan 的密码"
    tyblue " 3. XHTTP 的 UUID"
    yellow " 0. 返回"
    echo
    purple " 提示: 若要重置 VLESS 加密(vlessenc)密钥，请先在终端运行: rm -f /usr/local/etc/xray/vlessenc_keys.json"
    purple "       然后在此处修改任意协议的 ID/密码（或修改 XHTTP 的 path），脚本将自动重新生成全新的加密密钥对。"
    echo
    
    local flag=""
    while [[ ! "$flag" =~ ^(0|[1-3])$ ]]
    do
        read -p "您的选择是：" flag
    done
    
    [ $flag -eq 0 ] && return 0
    
    # 显示当前值
    local current_id
    local protocol_name
    if [ $flag -eq 1 ]; then
        current_id="$xid_1"
        protocol_name="REALITY UUID"
    elif [ $flag -eq 2 ]; then
        current_id="$xid_2"
        protocol_name="Trojan 密码"
    else
        current_id="$xid_3"
        protocol_name="XHTTP UUID"
    fi
    
    echo
    tyblue "当前 ${protocol_name}: ${current_id}"
    echo
    ask_if "是否要继续修改?[y/n]" || return 0
    
    # 输入新值
    local new_id=""
    while true
    do
        new_id=""
        echo
        tyblue "-------------请输入新的 ${protocol_name}-------------"
        tyblue "提示: 留空则自动生成UUID"
        read new_id
        
        # 如果留空，自动生成UUID
        if [ -z "$new_id" ]; then
            new_id="$(cat /proc/sys/kernel/random/uuid)"
            tyblue "已自动生成: $new_id"
        fi
        
        echo
        tyblue "您输入的值是：$new_id"
        ask_if "是否确定?[y/n]" && break
    done
    
    # 更新配置 - 只更新对应的配置文件
    if [ $flag -eq 1 ]; then
        xid_1="$new_id"
        generate_reality_inbound_file
        green "已更新 REALITY 配置文件: $xray_config_inbound_reality"
    elif [ $flag -eq 2 ]; then
        xid_2="$new_id"
        generate_trojan_inbound_file
        green "已更新 Trojan 配置文件: $xray_config_inbound_trojan"
    else
        xid_3="$new_id"
        generate_xhttp_inbound_file
        green "已更新 XHTTP 配置文件: $xray_config_inbound_xhttp"
    fi
    
    xray_safe_restart
    
    green "更换成功！"
    echo
    sleep 1s
    print_config_info
}


change_xray_path()
{
    get_config_info
    tyblue "您现在的path是：$path"
    ask_if "是否要继续?[y/n]" || return 0
    while true
    do
        path=""
        while [ -z "$path" ]
        do
            tyblue "---------------请输入新的path[/+字母数字、下划线或短横线，可分段]---------------"
            IFS= read -r path
            if ! validate_xhttp_path "$path"; then
                path=""
            fi
        done
        tyblue "您输入的path是：$path"
        ask_if "是否确定?[y/n]" && break
    done
    # 只更新 XHTTP 配置文件
    generate_xhttp_inbound_file || return 1
    green "已更新 XHTTP 配置文件: $xray_config_inbound_xhttp"
    config_nginx || return 1
    xray_nginx_safe_restart || return 1
    green "更换成功！！"
    print_config_info
}

# 修改 XHTTP 优选域名/IP（轻量操作，不重置域名/证书）
change_xhttp_cdn_domain()
{
    get_config_info

    echo -e "\n\n"
    tyblue "==================== 修改 XHTTP 优选域名/IP ===================="
    echo
    if [ -n "${xhttp_cdn_domain:-}" ]; then
        tyblue " 当前优选域名: ${xhttp_cdn_domain}"
    else
        tyblue " 当前状态: 未启用优选域名（直连模式）"
    fi
    tyblue " XHTTP 真实域名: ${domain_list[2]}"
    echo
    purple " 提示: 优选域名用于客户端连接地址（过 CDN 提速），"
    purple "       SNI 和 Host 始终使用真实域名 ${domain_list[2]}"
    purple " 常见推荐: cf.dyn.riotcdn.net.cdn.cloudflare.net"
    purple " 输入 'none' 或 'direct' 可禁用优选域名（恢复直连模式）"
    echo

    local new_cdn_domain=""
    read -p "请输入新的优选域名/IP [留空保持不变]: " new_cdn_domain

    # 留空 → 不修改
    if [ -z "$new_cdn_domain" ]; then
        green "未修改，保持当前配置"
        return 0
    fi

    # 输入 none/direct → 清除优选域名
    if [ "$new_cdn_domain" == "none" ] || [ "$new_cdn_domain" == "direct" ]; then
        xhttp_cdn_domain=""
        green "已禁用优选域名，恢复直连模式"
    else
        xhttp_cdn_domain="$new_cdn_domain"
        green "已设置优选域名/IP: $xhttp_cdn_domain"
    fi

    # 更新 nginx.conf 中的持久化注释
    if grep -q "^#xhttp_cdn_domain=" "$nginx_config" 2>/dev/null; then
        sed -i "s/^#xhttp_cdn_domain=.*/#xhttp_cdn_domain=${xhttp_cdn_domain}/" "$nginx_config"
    else
        # 如果注释行不存在，追加到文件末尾（在最后一个注释块中）
        echo "#xhttp_cdn_domain=${xhttp_cdn_domain}" >> "$nginx_config"
    fi

    # 重新生成订阅文件
    green "正在重新生成订阅文件..."
    save_subscription_file

    echo
    green "==================== 修改完成 ===================="
    echo
    sleep 1s

    print_config_info
}

simplify_system()
{
    if systemctl -q is-active xray || systemctl -q is-active nginx || systemctl -q is-active php-fpm; then
        yellow "请先停止Xray-TLS+Web"
        return 1
    fi
    [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
    check_important_dependence_installed tzdata tzdata
    get_system_info
    check_important_dependence_installed "procps" "procps-ng"
    yellow "警告："
    tyblue " 1. 此功不能保证在所有系统运行成功 (特别是某些VPS定制系统)，如果运行失败，可能导致VPS无法开机"
    tyblue " 2. 如果VPS上部署了 Xray-TLS+Web 以外的东西，可能被误删"
    ask_if "是否要继续?[y/n]" || return 0
    echo
    local save_ssh=0
    yellow "提示：精简系统可能导致ssh配置文件(/etc/ssh/sshd_config)恢复默认"
    tyblue "这可能导致ssh端口恢复默认(22)，且有些系统默认仅允许密钥登录(不允许密码登录)"
    tyblue "你可以自己备份ssh文件或使用脚本自动备份"
    ask_if "是否备份ssh配置文件?[y/n]" && save_ssh=1
    if [ $save_ssh -eq 1 ]; then
        enter_temp_dir
        cp /etc/ssh/sshd_config sshd_config
    fi
    uninstall_firewall
    if [ $release == "centos" ] || [[ "$release" == "centos-stream" ]] || [[ "$release" == "oracle" ]] || [ $release == "rhel" ] || [ $release == "fedora" ] || [ $release == "other-redhat" ]; then
        local temp_backup=()
        local temp_important=('openssh-server' 'initscripts' 'tar')
        for i in "${temp_important[@]}"
        do
            rpm -q "$i" > /dev/null 2>&1 && temp_backup+=("$i")
        done
        local temp_remove_list=('openssl' 'perl*' 'xz' 'libselinux-utils' 'zip' 'unzip' 'bzip2' 'wget' 'procps-ng' 'procps' 'iproute' 'dbus-glib' 'udisk*' 'libudisk*' 'gdisk*' 'libblock*' '*-devel' 'nginx*')
        #libxmlb
        if ! $dnf -y remove "${temp_remove_list[@]}"; then
            for i in "${temp_remove_list[@]}"
            do
                $dnf -y remove "$i"
            done
        fi
        for i in "${temp_backup[@]}"
        do
            check_important_dependence_installed "" "$i"
        done
    else
        local debian_remove_packages=('^cron$' '^anacron$' '^cups' '^foomatic' '^openssl$' '^snapd$' '^kdump-tools$' '^flex$' '^make$' '^automake$' '^cloud-init' '^pkg-config$' '^gcc-[1-9][0-9]*$' '^cpp-[1-9][0-9]*$' '^curl$' '^python' '^libpython' '^dbus$' '^at$' '^open-iscsi$' '^rsyslog$' '^acpid$' '^libnetplan0$' '^glib-networking-common$' '^bcache-tools$' '^bind([0-9]|-|$)' '^lshw$' '^thermald' '^libdbus' '^libevdev' '^libupower' '^readline-common$' '^libreadline' '^xz-utils$' '^selinux-utils$' '^wget$' '^zip$' '^unzip$' '^bzip2$' '^finalrd$' '^cryptsetup' '^libplymouth' '^lib.*-dev$' '^perl$' '^perl-modules' '^x11' '^libx11' '^qemu' '^xdg-' '^libglib' '^libicu' '^libxml' '^liburing' '^libisc' '^libdns' '^isc-' '^net-tools$' '^xxd$' '^xkb-data$' '^lsof$' '^task' '^usb' '^libusb' '^doc' '^libwrap' '^libtext' '^libmagic' '^libpci' '^liblocale' '^keyboard' '^libuni[^s]' '^libpipe' '^man-db$' '^manpages' '^liblock' '^liblog' '^libxapian' '^libpsl' '^libpap' '^libgs[0-9]' '^libpaper' '^postfix' '^nginx' '^libnginx' '^libpop' '^libslang' '^apt-utils$' '^google')
        local debian_keep_packages=('apt-utils' 'whiptail' 'initramfs-tools' 'isc-dhcp-client' 'netplan.io' 'openssh-server' 'network-manager' 'ifupdown' 'ifupdown-ng' 'ca-certificates')
        local remove_packages=()
        local keep_packages=()
        for i in "${debian_keep_packages[@]}"
        do
            LANG="en_US.UTF-8" LANGUAGE="en_US:en" dpkg -s "$i" 2>/dev/null | grep -qi 'status[ '$'\t]*:[ '$'\t]*install[ '$'\t]*ok[ '$'\t]*installed[ '$'\t]*$' && keep_packages+=("$i")
        done
        keep_packages+=($(dpkg --list 'grub*' | grep '^[ '$'\t]*ii[ '$'\t]' | awk '{print $2}'))
        dpkg -l | grep '^[ '$'\t]*ii[ '$'\t]' | awk '{print $2}' | cut -d : -f 1 > temp || true
        for package in "${debian_remove_packages[@]}"
        do
            if grep -q "$package" temp; then
                tyblue "将删除软件包：$package"
                remove_packages+=("$package")
            fi
        done
        cp /etc/apt/sources.list sources.list.bak
        sed -i 's#https://#http://#g' /etc/apt/sources.list
        #'^libp11' '^libtasn' '^libkey' '^libnet'
        if ! apt_auto_remove_purge "${remove_packages[@]}"; then
            $apt update
            $apt -y -f --no-install-recommends install
            if ! apt_auto_remove_purge "${remove_packages[@]}"; then
                red    "精简系统时有错误发生[某些软件包卸载失败]"
                echo
                tyblue "如果您是小白，建议选择n终止卸载，如果后续仍有出现错误，请重装系统"
                echo
                tyblue "否则，可以按照以下步骤尝试修复："
                tyblue " 1. 阅读错误信息，找到导致卸载错误的软件包；手动运行这条命令可能可以帮助寻找错误包： $apt -f --no-install-recommends install [在终端中运行，参考2]"
                tyblue " 2. 按ctrl+z将脚本挂在后台，也可尝试新建一个终端[不一定能新建成功]"
                tyblue " 3. 如果能看出导致卸载错误的原因并解决是最好；如果不能，运行 '$apt update && $apt --no-install-recommends install 软件包名' 手动升级该软件包"
                tyblue " 4. 运行fg命令返回脚本[对应ctrl+z命令]"
                tyblue " 5. 在完成上述步骤后，选择y继续卸载"
                echo
                if ask_if "继续卸载?[y/n]"; then
                    if ! apt_auto_remove_purge "${remove_packages[@]}"; then
                        red "卸载失败！"
                        tyblue "按回车键继续，如果后续仍有出现错误，请重装系统"
                        read -r -s -n 1 || true
                    fi
                fi
            fi
        fi
        for i in "${keep_packages[@]}"
        do
            check_important_dependence_installed "$i" ""
        done
        mv sources.list.bak /etc/apt/sources.list
    fi
    ([[ $nginx_is_installed -eq 1 ]] || [[ $php_is_installed -eq 1 ]] || [[ $is_installed -eq 1 ]]) && install_epel
    [[ $nginx_is_installed -eq 1 ]] && install_nginx_dependence
    [[ $php_is_installed -eq 1 ]] && install_php_dependence
    [[ $is_installed -eq 1 ]] && install_acme_dependence
    if [ $save_ssh -eq 1 ]; then
        cp sshd_config /etc/ssh/sshd_config
        cd /
        rm -rf "$temp_dir"
        systemctl restart $ssh_service
    fi
    green "精简完成"
}
repair_tuige()
{
    yellow "尝试修复退格键异常问题，退格键正常请不要修复"
    ask_if "是否要继续?[y/n]" || return 0
    if stty -a | grep -q 'erase = ^?'; then
        stty erase '^H'
    elif stty -a | grep -q 'erase = ^H'; then
        stty erase '^?'
    fi
    green "修复完成！！"
}
change_dns()
{
    red    "注意！！"
    red    "1.部分云服务商[如阿里云]使用本地服务器作为软件包源，修改dns后需要换源！！"
    red    "  如果不明白，那么请在安装完成后再修改dns，并且修改完后不要重新安装"
    red    "2.Ubuntu系统重启后可能会恢复原dns"
    tyblue "此操作将修改dns服务器为1.1.1.1和1.0.0.1[cloudflare公共dns]"
    ask_if "是否要继续?[y/n]" || return 0
    if ! grep -q "#This file has been edited by Xray-TLS-Web-setup-script" /etc/resolv.conf; then
        sed -i 's/^[ \t]*nameserver[ \t][ \t]*/#&/' /etc/resolv.conf
        {
            echo
            echo 'nameserver 1.1.1.1'
            echo 'nameserver 1.0.0.1'
            echo '#This file has been edited by Xray-TLS-Web-setup-script'
        } >> /etc/resolv.conf
    fi
    green "修改完成！！"
}

# 读取REALITY配置
readRealityConfig()
{
    # 检查 xray 是否已安装
    if [ ! -f "/usr/local/bin/xray" ]; then
        yellow "检测到 xray 未安装，将先安装 xray..."
        install_update_xray
    fi

    echo -e "\n\n\n"
    tyblue "---------------------配置 REALITY---------------------"
    
    # 自动使用第一个域名作为 serverName
    reality_server_names="${domain_list[0]}"
    tyblue "REALITY serverName: $reality_server_names"
    
    # dest 设置为 Nginx unix socket
    reality_dest="/dev/shm/nginx/reality_web.sock"
    tyblue "REALITY dest: $reality_dest [回落到Nginx]"
    
    # 生成密钥对
    green "正在生成 REALITY 密钥对..."
    local key_output=""
    key_output=$(/usr/local/bin/xray x25519 2>/dev/null || true)

    reality_private_key=$(echo "$key_output" | awk '/^PrivateKey:/ {print $2}')
    reality_password=$(echo "$key_output" | awk '/^Password/ {print $(NF)}')

    if [ -z "$reality_private_key" ] || [ -z "$reality_password" ]; then
        red "密钥生成失败！xray 输出如下："
        echo "$key_output"
        exit 1
    fi

    green "密钥生成成功!"
    tyblue "PrivateKey: $reality_private_key"
    tyblue "Password : $reality_password"

    # 生成shortIds
    tyblue "请输入shortIds [多个用空格分隔，留空则自动生成]"
    tyblue "格式: 空字符串和随机hex，例如: \"\" \"abc123\""
    read -p "shortIds: " reality_short_ids
    
    if [ -z "$reality_short_ids" ]; then
        # 自动生成：空字符串和随机hex
        local random_id=$(head -c 8 /dev/urandom | xxd -p 2>/dev/null || openssl rand -hex 8)
        reality_short_ids="\"\" \"${random_id}\""
        green "已自动生成shortIds: $reality_short_ids"
    fi
    
    echo
    tyblue "REALITY配置完成："
    tyblue "Dest: $reality_dest"
    tyblue "ServerNames: $reality_server_names"
    tyblue "ShortIds: $reality_short_ids"
    echo
}

change_reality_config()
{
    get_config_info

    echo -e "\\n\\n"
    tyblue "==================== 当前 REALITY 配置 ===================="
    yellow "  ServerNames: $reality_server_names"
    yellow "  ShortIds:    $reality_short_ids"
    yellow "  PrivateKey:  $reality_private_key"
    yellow "  Password:   $reality_password"
    echo
    
    tyblue "-------------请选择要修改的项-------------"
    tyblue " 1. 重新生成密钥对 (PrivateKey + Password)"
    tyblue " 2. 重新生成 ShortIds"
    tyblue " 3. 修改 ServerNames"
    yellow " 0. 返回"
    echo
    
    local choice=""
    while [[ ! "$choice" =~ ^(0|[1-3])$ ]]
    do
        read -p "您的选择是：" choice
    done
    
    [[ $choice -eq 0 ]] && return 0
    
    if [[ $choice -eq 1 ]]; then
        # 重新生成密钥对
        echo
        green "正在生成新的密钥对..."
        
        if [ ! -f "/usr/local/bin/xray" ]; then
            red "xray 未安装，无法生成密钥！"
            return 1
        fi
        
        local key_output=$(/usr/local/bin/xray x25519)
        reality_private_key=$(awk '/^PrivateKey:/ {print $2}' <<<"$key_output")
        reality_password=$(awk '/^Password/ {print $(NF)}' <<<"$key_output")
        
        if [ -z "$reality_private_key" ] || [ -z "$reality_password" ]; then
            red "密钥生成失败！"
            yellow "xray 输出："
            echo "$key_output"
            return 1
        fi
        
        green "新密钥生成成功！"
        yellow "PrivateKey: $reality_private_key"
        yellow "Password:  $reality_password"
        echo
    elif [[ $choice -eq 2 ]]; then
        # 重新生成 ShortIds
        echo
        green "正在生成新的 ShortIds..."
        
        local random_id=$(head -c 8 /dev/urandom | xxd -p 2>/dev/null || openssl rand -hex 8)
        reality_short_ids="\"\" \"${random_id}\""
        
        green "ShortIds 已重新生成"
        yellow "ShortIds: $reality_short_ids"
        echo
        
    elif [[ $choice -eq 3 ]]; then
        # 修改 ServerNames
        echo
        tyblue "当前 ServerNames: $reality_server_names"
        echo
        tyblue "请输入新的 ServerNames [多个用空格分隔]："
        tyblue "建议使用当前域名: ${domain_list[0]}"
        echo
        
        local new_server_names=""
        read -p "ServerNames: " new_server_names
        
        if [ -z "$new_server_names" ]; then
            red "ServerNames 不能为空！"
            return 1
        fi
        
        reality_server_names="$new_server_names"
        green "ServerNames 已修改"
        yellow "新 ServerNames: $reality_server_names"
        echo
    fi

    # 只更新 REALITY 配置文件
    generate_reality_inbound_file
    green "已更新 REALITY 配置文件: $xray_config_inbound_reality"

    xray_safe_restart
}

# 管理 Xray 多文件配置
view_xray_merged_config()
{
    if [ ! -d "$xray_config_dir" ]; then
        red "Xray 配置目录不存在: $xray_config_dir"
        return 1
    fi
    
    echo -e "\\n"
    tyblue "==================== Xray 多文件配置管理 ===================="
    tyblue "配置目录: $xray_config_dir"
    echo
    
    # 统计配置文件
    local total_files=$(ls "$xray_config_dir"/*.json 2>/dev/null | wc -l)
    local script_files=$(ls "$xray_config_dir"/*.json 2>/dev/null | grep -E "/(00|10|20|21|22|50|60|69)_" | wc -l)
    local user_files=$((total_files - script_files))
    
    tyblue "配置文件统计:"
    green "  脚本管理的配置: ${script_files} 个"
    if [ $user_files -gt 0 ]; then
        yellow "  用户自定义配置: ${user_files} 个"
    else
        tyblue "  用户自定义配置: 0 个"
    fi
    echo
    
    tyblue "脚本管理的配置文件 (重装时会被覆盖):"
    tyblue "  00_*.json - 日志配置"
    tyblue "  10_*.json - DNS配置"
    tyblue "  20_*.json - REALITY入站"
    tyblue "  21_*.json - Trojan入站"
    tyblue "  22_*.json - XHTTP入站"
    tyblue "  50_*.json - 路由规则"
    tyblue "  60_*.json - 直连出站"
    tyblue "  69_*.json - 阻止出站 (tail)"
    echo
    yellow "提示: 用户自定义配置请使用其他编号 (如 30_, 40_, 55_ 等)"
    echo
    
    # ========== 主循环 - 操作后返回菜单而不是退出 ==========
    while true; do
        tyblue "-------------请选择操作-------------"
        tyblue " 1. 查看合并后的完整配置"
        tyblue " 2. 查看单个配置文件"
        tyblue " 3. 验证配置是否正确"
        tyblue " 4. 列出所有配置文件"
        tyblue " 5. 备份用户自定义配置"
        tyblue " 6. 查看配置文件编号说明"
        yellow " 0. 返回主菜单"
        echo

        local choice=""
        while [[ ! "$choice" =~ ^(0|[1-6])$ ]]
        do
            read -p "您的选择是：" choice
        done

        [[ $choice -eq 0 ]] && return 0

        if [[ $choice -eq 1 ]]; then
            echo -e "\\n"
            tyblue "==================== 合并后的完整配置 ===================="
            if ! /usr/local/bin/xray run -confdir "$xray_config_dir" -dump 2>&1; then
                red "配置合并失败，请修正上述配置错误后重试"
            fi
            echo
            yellow "按回车键返回菜单..."
            read -r -s -n 1 || true
        elif [[ $choice -eq 2 ]]; then
            echo -e "\\n"
            tyblue "可查看的配置文件:"
            local files=($(ls "$xray_config_dir"/*.json 2>/dev/null))
            local i=1
            for f in "${files[@]}"; do
                local fname=$(basename "$f")
                # 标记用户配置
                if echo "$fname" | grep -qE "^(00|10|20|21|22|50|60|69)_"; then
                    tyblue "  $i. $fname [脚本管理]"
                else
                    yellow "  $i. $fname [用户自定义]"
                fi
                ((i++)) || true
            done
            echo

            local file_choice=""
            read -p "请输入文件编号：" file_choice

            if [[ "$file_choice" =~ ^[0-9]+$ ]] && [ "$file_choice" -ge 1 ] && [ "$file_choice" -le "${#files[@]}" ]; then
                local selected_file="${files[$((file_choice-1))]}"
                echo -e "\\n"
                tyblue "==================== $(basename "$selected_file") ===================="
                cat "$selected_file"
                echo
                yellow "按回车键返回菜单..."
                read -r -s -n 1 || true
            else
                red "无效的选择"
                yellow "按回车键返回菜单..."
                read -r -s -n 1 || true
            fi
        elif [[ $choice -eq 3 ]]; then
            echo -e "\\n"
            tyblue "==================== 配置验证 ===================="
            if /usr/local/bin/xray run -confdir "$xray_config_dir" -test 2>&1; then
                green "配置验证通过！"
            else
                red "配置验证失败！"
            fi
            echo
            yellow "按回车键返回菜单..."
            read -r -s -n 1 || true
        elif [[ $choice -eq 4 ]]; then
            echo -e "\\n"
            tyblue "==================== 配置文件列表 ===================="
            ls -la "$xray_config_dir"/*.json 2>/dev/null
            echo
            list_user_xray_configs
            echo
            yellow "按回车键返回菜单..."
            read -r -s -n 1 || true
        elif [[ $choice -eq 5 ]]; then
            echo -e "\\n"
            if [ $user_files -eq 0 ]; then
                yellow "没有检测到用户自定义配置文件"
            else
                backup_user_xray_configs
            fi
            echo
            yellow "按回车键返回菜单..."
            read -r -s -n 1 || true
        elif [[ $choice -eq 6 ]]; then
            echo -e "\\n"
            tyblue "==================== 配置文件编号说明 ===================="
            echo
            tyblue "Xray 多文件配置按文件名排序后依次加载并合并。"
            tyblue "编号越小越先加载，后加载的配置会覆盖或补充前面的配置。"
            echo
            tyblue "脚本使用的编号 (请勿使用):"
            yellow "  00 - 日志配置 (log)"
            yellow "  10 - DNS 配置 (dns)"
            yellow "  20 - REALITY 入站 (inbounds)"
            yellow "  21 - Trojan 入站 (inbounds)"
            yellow "  22 - XHTTP 入站 (inbounds)"
            yellow "  50 - 路由规则 (routing)"
            yellow "  60 - 直连出站 (outbounds)"
            yellow "  69 - 阻止出站 (outbounds, tail 确保在最后)"
            echo
            tyblue "建议用户使用的编号:"
            green "  05 - 自定义日志配置 (会覆盖 00 的设置)"
            green "  15 - 自定义 DNS 配置"
            green "  25-49 - 自定义入站 (如 SOCKS 代理、额外的 VLESS 等)"
            green "  55 - 自定义路由规则 (会与 50 合并)"
            green "  61-68 - 自定义出站 (如代理链、负载均衡等)"
            echo
            tyblue "示例：添加一个 SOCKS5 入站"
            tyblue "  文件名：25_inbound_socks.json"
            tyblue "  内容:"
            echo '  {'
            echo '    "inbounds": [{'
            echo '      "tag": "socks-in",'
            echo '      "port": 1080,'
            echo '      "protocol": "socks",'
            echo '      "settings": { "auth": "noauth" }'
            echo '    }]'
            echo '  }'
            echo
            yellow "按回车键返回菜单..."
            read -r -s -n 1 || true
        fi
    done
}

# 生成 VLESS 分享链接（完全符合标准）
generate_vless_share_link()
{
    local protocol="$1"  # 1=REALITY, 3=XHTTP
    
    if [ $protocol -eq 1 ]; then
        # ============ VLESS + Vision + REALITY ============
        local reality_domain="${domain_list[0]}"
        
        # shortId: 取第一个（可能为空字符串）
        local first_short_id="${reality_short_ids%% *}"
        first_short_id="${first_short_id//\"/}"
        
        # serverName: 取第一个
        local server_name="${reality_server_names%% *}"
        server_name="${server_name//\"/}"
        
        # 构建链接（严格按照标准）
        # vless://uuid@host:port?参数#描述
        local link="vless://${xid_1}@${reality_domain}:443"
        
        # 必需参数
        link+="?type=tcp"                    # 传输方式
        link+="&security=reality"            # 底层安全
        link+="&fp=chrome"                   # 指纹（REALITY必需）
        link+="&pbk=${reality_password}"     # Password（REALITY必需）
        link+="&sid=${first_short_id}"       # ShortId（可为空）
        link+="&flow=xtls-rprx-vision"       # Flow（XTLS必需）
        
        # SNI（可选，但推荐）
        if [ -n "$server_name" ]; then
            link+="&sni=${server_name}"
        fi
        
        # 描述文字（推荐）
        link+="#VLESS-REALITY-VISION"
        
        echo "$link"
        
    elif [ $protocol -eq 3 ]; then
        local xhttp_domain="${domain_list[2]}"
        local server_address="${xhttp_cdn_domain:-$xhttp_domain}"
        local encoded_path=$(urlencode "$path")
        local alpn_val="h3,h2,http/1.1"
        local encoded_alpn=$(urlencode "$alpn_val")
        
        # 构造 extra 基础配置 (仅包含 Mihomo 能识别的驼峰键名)
        local extra_base_json=$(cat <<EOF
{
  "xPaddingBytes": "$xhttp_padding",
  "xPaddingObfsMode": true,
  "xPaddingKey": "$xhttp_padding_key",
  "xPaddingHeader": "$xhttp_padding_header",
  "xPaddingPlacement": "$xhttp_padding_placement",
  "xPaddingMethod": "$xhttp_padding_method",
  "noGRPCHeader": $xhttp_grpc_header,
  "xmux": {
    "maxConcurrency": "$xhttp_xmux_max_concurrency",
    "maxConnections": "$xhttp_xmux_max_connections",
    "cMaxReuseTimes": "$xhttp_xmux_c_reuse_times",
    "hMaxRequestTimes": "$xhttp_xmux_request_times",
    "hMaxReusableSecs": "$xhttp_xmux_reusable_secs"
  }
}
EOF
)
        local encoded_extra_base=$(urlencode "$extra_base_json")

        # 第一条：普通 XHTTP (上下行同线路)
        local link_normal="vless://${xid_3}@${server_address}:443"
        link_normal+="?type=xhttp&security=tls&fp=chrome&alpn=${encoded_alpn}&sni=${xhttp_domain}&host=${xhttp_domain}&path=${encoded_path}&mode=${xhttp_client_mode}"
        if [ -n "$xhttp_encryption" ]; then
            link_normal+="&encryption=$(urlencode "$xhttp_encryption")"
        fi
        link_normal+="&extra=${encoded_extra_base}"
        link_normal+="#VLESS-XHTTP-TLS"
        
        # 第二条：上下行分离 (上行 IPv4, 下行 IPv6 示例节点)
        local ipv6_domain="${ipv6_download_domain:-ipv6.cloudflare.com}"
        
        # 构造带有 downloadSettings 的 extra JSON (适配 Mihomo 解析逻辑)
        local extra_split_json=$(cat <<EOF
{
  "xPaddingBytes": "$xhttp_padding",
  "xPaddingObfsMode": true,
  "xPaddingKey": "$xhttp_padding_key",
  "xPaddingHeader": "$xhttp_padding_header",
  "xPaddingPlacement": "$xhttp_padding_placement",
  "xPaddingMethod": "$xhttp_padding_method",
  "noGRPCHeader": $xhttp_grpc_header,
  "xmux": {
    "maxConcurrency": "$xhttp_xmux_max_concurrency",
    "maxConnections": "$xhttp_xmux_max_connections",
    "cMaxReuseTimes": "$xhttp_xmux_c_reuse_times",
    "hMaxRequestTimes": "$xhttp_xmux_request_times",
    "hMaxReusableSecs": "$xhttp_xmux_reusable_secs"
  },
  "downloadSettings": {
    "address": "$ipv6_domain",
    "port": 443,
    "network": "xhttp",
    "security": "tls",
    "tlsSettings": {
      "serverName": "$xhttp_domain",
      "alpn": ["h2"],
      "fingerprint": "chrome"
    },
    "xhttpSettings": {
      "path": "$path",
      "host": "$xhttp_domain",
      "extra": {
        "xPaddingBytes": "$xhttp_padding",
        "xPaddingObfsMode": true,
        "xPaddingKey": "$xhttp_padding_key",
        "xPaddingHeader": "$xhttp_padding_header",
        "xPaddingPlacement": "$xhttp_padding_placement",
        "xPaddingMethod": "$xhttp_padding_method",
        "noGRPCHeader": $xhttp_grpc_header,
        "xmux": {
          "maxConcurrency": "$xhttp_xmux_max_concurrency",
          "maxConnections": "$xhttp_xmux_max_connections",
          "cMaxReuseTimes": "$xhttp_xmux_c_reuse_times",
          "hMaxRequestTimes": "$xhttp_xmux_request_times",
          "hMaxReusableSecs": "$xhttp_xmux_reusable_secs",
          "hKeepAlivePeriod": $xhttp_xmux_h_keepalive
        }
      }
    }
  }
}
EOF
)
        local encoded_extra_split=$(urlencode "$extra_split_json")

        local link_split="vless://${xid_3}@${server_address}:443"
        link_split+="?type=xhttp&security=tls&fp=chrome&alpn=${encoded_alpn}&sni=${xhttp_domain}&host=${xhttp_domain}&path=${encoded_path}&mode=${xhttp_client_mode}"
        if [ -n "$xhttp_encryption" ]; then
            link_split+="&encryption=$(urlencode "$xhttp_encryption")"
        fi
        link_split+="&extra=${encoded_extra_split}"
        link_split+="#VLESS-XHTTP-IPV6-Split"

        # 输出两条链接
        echo "$link_normal"
        echo "$link_split"
    fi
}


save_subscription_file()
{
    # 1. 定义订阅目录
    local sub_dir="${nginx_prefix}/html/subs"
    mkdir -p "$sub_dir"
    
    # 2. 读取或生成订阅token(保持订阅地址不变)
    local token_file="${nginx_prefix}/sub_token.txt"
    if [ ! -f "$token_file" ]; then
        head -c 16 /proc/sys/kernel/random/uuid | tr -d '-' > "$token_file"
    fi
    local sub_token=$(cat "$token_file")
    local sub_file="${sub_dir}/${sub_token}"
    
    # 3. 按固定顺序生成三个协议的分享链接
    # 顺序: REALITY → Trojan → XHTTP
    local reality_link=$(generate_vless_share_link 1)
    local trojan_link=$(generate_trojan_share_link)
    local xhttp_link=$(generate_vless_share_link 3)
    
    # 4. 转换为 Base64 并保存
    cat > "$sub_file" << EOF
${reality_link}
${trojan_link}
${xhttp_link}
EOF
    
    # 去除空行并 base64 编码
    sed -i '/^$/d' "$sub_file"
    base64 -w 0 "$sub_file" > "${sub_file}.tmp"
    mv "${sub_file}.tmp" "$sub_file"
    
    # 5. 设置权限
    chmod 644 "$sub_file"

    # 6. 同时生成一个简单的 yaml 文件，将四个配置都写到 proxies 中，方便 mihomo 测试
    local yaml_file="${sub_file}.yaml"
    
    local reality_domain="${domain_list[0]}"
    local first_short_id="${reality_short_ids%% *}"
    first_short_id="${first_short_id//\"/}"
    local server_name="${reality_server_names%% *}"
    server_name="${server_name//\"/}"
    
    local trojan_domain="${domain_list[1]}"
    local xhttp_domain="${domain_list[2]}"
    local server_address="${xhttp_cdn_domain:-$xhttp_domain}"
    local ipv6_domain="${ipv6_download_domain:-ipv6.cloudflare.com}"

    cat > "$yaml_file" << EOF
# ==================== Mihomo (Clash Meta) Config ====================
# Generated at: $(date '+%Y-%m-%d %H:%M:%S')
# ====================================================================

port: 7890
socks-port: 7891
mixed-port: 7892
allow-lan: false
mode: rule
log-level: info
ipv6: true
external-controller: 127.0.0.1:9090

dns:
  enable: true
  ipv6: true
  listen: 0.0.0.0:1053
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  nameserver:
    - 119.29.29.29
    - 223.5.5.5
  fallback:
    - 1.1.1.1
    - 8.8.8.8

proxies:
  - name: "VLESS-REALITY-VISION"
    type: vless
    server: "${reality_domain}"
    port: 443
    uuid: "${xid_1}"
    network: tcp
    udp: true
    flow: xtls-rprx-vision
    tls: true
    servername: "${server_name}"
    client-fingerprint: chrome
    skip-cert-verify: false
    packet-encoding: xudp
    reality-opts:
      public-key: "${reality_password}"
      short-id: "${first_short_id}"
      support-x25519mlkem768: true

  - name: "Trojan-TLS"
    type: trojan
    server: "${trojan_domain}"
    port: 443
    password: "${xid_2}"
    udp: true
    tls: true
    sni: "${trojan_domain}"
    client-fingerprint: chrome
    skip-cert-verify: false

  - name: "VLESS-XHTTP-TLS"
    type: vless
    server: "${server_address}"
    port: 443
    uuid: "${xid_3}"
    udp: true
    tls: true
    servername: "${xhttp_domain}"
    client-fingerprint: chrome
    alpn:
      - h2
    network: xhttp
    encryption: "${xhttp_encryption:-none}"
    xhttp-opts:
      path: "${path}"
      host: "${xhttp_domain}"
      mode: "${xhttp_client_mode}"
      no-grpc-header: ${xhttp_grpc_header}
      x-padding-bytes: "${xhttp_padding}"
      x-padding-obfs-mode: true
      x-padding-key: "${xhttp_padding_key}"
      x-padding-header: "${xhttp_padding_header}"
      x-padding-placement: "${xhttp_padding_placement}"
      x-padding-method: "${xhttp_padding_method}"
      no-sse-header: ${xhttp_sse_header}
      reuse-settings:
        max-concurrency: "${xhttp_xmux_max_concurrency}"
        max-connections: "${xhttp_xmux_max_connections}"
        c-max-reuse-times: "${xhttp_xmux_c_reuse_times}"
        h-max-request-times: "${xhttp_xmux_request_times}"
        h-max-reusable-secs: "${xhttp_xmux_reusable_secs}"

  - name: "VLESS-XHTTP-IPV6-Split"
    type: vless
    server: "${server_address}"
    port: 443
    uuid: "${xid_3}"
    udp: true
    tls: true
    servername: "${xhttp_domain}"
    client-fingerprint: chrome
    alpn:
      - h2
    network: xhttp
    encryption: "${xhttp_encryption:-none}"
    xhttp-opts:
      path: "${path}"
      host: "${xhttp_domain}"
      mode: "${xhttp_client_mode}"
      no-grpc-header: ${xhttp_grpc_header}
      x-padding-bytes: "${xhttp_padding}"
      x-padding-obfs-mode: true
      x-padding-key: "${xhttp_padding_key}"
      x-padding-header: "${xhttp_padding_header}"
      x-padding-placement: "${xhttp_padding_placement}"
      x-padding-method: "${xhttp_padding_method}"
      no-sse-header: ${xhttp_sse_header}
      reuse-settings:
        max-concurrency: "${xhttp_xmux_max_concurrency}"
        max-connections: "${xhttp_xmux_max_connections}"
        c-max-reuse-times: "${xhttp_xmux_c_reuse_times}"
        h-max-request-times: "${xhttp_xmux_request_times}"
        h-max-reusable-secs: "${xhttp_xmux_reusable_secs}"
      download-settings:
        server: "${ipv6_domain}"
        port: 443
        tls: true
        servername: "${xhttp_domain}"
        client-fingerprint: chrome
        alpn:
          - h2
        path: "${path}"
        host: "${xhttp_domain}"
        encryption: "${xhttp_encryption:-none}"
        reuse-settings:
          max-concurrency: "${xhttp_xmux_max_concurrency}"
          max-connections: "${xhttp_xmux_max_connections}"
          c-max-reuse-times: "${xhttp_xmux_c_reuse_times}"
          h-max-request-times: "${xhttp_xmux_request_times}"
          h-max-reusable-secs: "${xhttp_xmux_reusable_secs}"
          h-keep-alive-period: ${xhttp_xmux_h_keepalive}

proxy-groups:
  - name: "节点选择"
    type: select
    proxies:
      - "自动选择"
      - "VLESS-REALITY-VISION"
      - "Trojan-TLS"
      - "VLESS-XHTTP-TLS"
      - "VLESS-XHTTP-IPV6-Split"
      - "DIRECT"

  - name: "自动选择"
    type: url-test
    url: http://www.gstatic.com/generate_204
    interval: 300
    tolerance: 50
    proxies:
      - "VLESS-REALITY-VISION"
      - "Trojan-TLS"
      - "VLESS-XHTTP-TLS"
      - "VLESS-XHTTP-IPV6-Split"

rules:
  - MATCH,节点选择
EOF

    chmod 644 "$yaml_file"
    
    # 7. 显示订阅地址
    local main_domain="${domain_list[0]}"
    
    echo
    green "=================================================="
    green "订阅链接已生成 (请务必妥善保管):"
    tyblue "https://${main_domain}/subs/${sub_token}"
    echo
    green "Mihomo (Clash Meta) 配置文件已生成:"
    tyblue "https://${main_domain}/subs/${sub_token}.yaml"
    green "=================================================="
    echo
    purple "订阅说明:"
    purple "  - 包含 3 个协议: REALITY + Trojan + XHTTP"
    purple "  - 提供了通用的 Base64 订阅链接以及直观的 Mihomo YAML 配置文件链接"
    purple "  - 客户端会自动选择最优协议"
    purple "  - 订阅地址不会变化,可长期使用"
    purple "  - 配置更新后,客户端会自动获取新配置"
    echo
}


save_share_links()
{
    local share_file="${nginx_prefix}/share_links.txt"
    
 cat > "$share_file" << EOF
# ==================== Xray-REALITY+Web 分享链接 ====================
# 架构: Nginx 前置 + Xray 后置
# 生成时间: $(date '+%Y-%m-%d %H:%M:%S')
# ====================================================================

EOF
    
    # REALITY 分享链接
    cat >> "$share_file" << EOF
# ==================== VLESS-Vision-REALITY ====================
# 特点: 无需证书,抗主动探测,推荐直连使用
# 域名: ${domain_list[0]}
# ================================================================

EOF
    generate_vless_share_link 1 >> "$share_file"
    echo -e "\n" >> "$share_file"
    
    # Trojan 分享链接
    cat >> "$share_file" << EOF
# ==================== Trojan-TLS ====================
# 特点: 传统协议,兼容性好,支持CDN
# 域名: ${domain_list[1]}
# ====================================================

EOF
    generate_trojan_share_link >> "$share_file"
    echo -e "\n" >> "$share_file"
    
    # XHTTP 分享链接
    cat >> "$share_file" << EOF
# ==================== VLESS-XHTTP-TLS ====================
# 特点: 支持CDN中转,可隐藏真实IP
# 域名: ${domain_list[2]}
# =========================================================
1. 普通 XHTTP（上下行同线路，最稳定推荐）：
EOF
    local xhttp_links xhttp_link_normal xhttp_link_split
    xhttp_links="$(generate_vless_share_link 3)"
    xhttp_link_normal="${xhttp_links%%$'\n'*}"
    xhttp_link_split="${xhttp_links##*$'\n'}"

    printf '%s\n' "$xhttp_link_normal" >> "$share_file"
    
    cat >> "$share_file" << EOF

2. 上下行分离 XHTTP（上行 IPv4 自己的服务器，下行 IPv6 公共节点）：

EOF
    printf '%s\n' "$xhttp_link_split" >> "$share_file"
    
    cat >> "$share_file" << EOF
# ==================== 详细配置信息 ====================

EOF
    
    # REALITY 详细配置
    local first_short_id="${reality_short_ids%% *}"
    first_short_id="${first_short_id//\"/}"
        
    cat >> "$share_file" << EOF
# ---------- REALITY 配置 ----------
协议: VLESS
传输: TCP (RAW)
安全: REALITY
地址: ${domain_list[0]}
端口: 443
UUID: ${xid_1}
Flow: xtls-rprx-vision

REALITY 参数:
  Password (pbk): ${reality_password}
  ShortId   (sid): ${first_short_id}
  ServerName(sni): ${reality_server_names}
  Fingerprint(fp): chrome

架构说明:
  客户端 → 443端口(Nginx SNI分流)
         → 识别域名"${domain_list[0]}"
         → Unix Socket → Xray REALITY
         → 验证成功: 正常代理
         → 验证失败: 回落到伪装网站

EOF
    
    # Trojan 详细配置
    cat >> "$share_file" << EOF
# ---------- Trojan 配置 ----------
协议: Trojan
传输: TCP
安全: TLS
地址: ${domain_list[1]}
端口: 443
密码: ${xid_2}

架构说明:
  客户端 → 443端口(Nginx SNI分流)
         → 识别域名"${domain_list[1]}"
         → Unix Socket → Xray TLS终止
         → 验证Trojan密码
         → 验证成功: 正常代理
         → 验证失败: 回落到伪装网站

EOF
    
    # XHTTP 详细配置
    cat >> "$share_file" << EOF
# ---------- XHTTP 配置 ----------
协议: VLESS
传输: XHTTP
安全: TLS
地址: ${domain_list[2]}
端口: 443
UUID: ${xid_3}
路径: ${path}

架构说明:
  客户端 → 443端口(Nginx SNI分流)
         → 识别域名"${domain_list[2]}"
         → Unix Socket → Nginx TLS终止
         → 匹配路径"${path}": grpc_pass → Xray XHTTP
         → 不匹配路径: 由 Nginx 提供伪装网站

CDN 配置(可选):
  如需使用CDN隐藏真实IP:
  1. 将 ${domain_list[2]} 的DNS记录
     从 A 记录改为 CNAME 记录
  2. CNAME 指向 CDN 提供的域名
  3. 客户端配置保持不变
# ---------- 高级用法示例 ----------

1. 低延迟多路复用（日常推荐）：
   "xmux": { "maxConcurrency": "16-32" }

2. 单线程测速（大文件下载）：
   "xmux": { "maxConcurrency": 1 }

3. 过 CDN 隐藏源 IP：
   - DNS 将 ${domain_list[2]} 改为 CNAME 指向 CDN 域名
   - 客户端 address 填优选 IP，serverName 填 ${domain_list[2]}

# ---------- 上下行分离完整配置（直接复制使用） ----------
# 场景：上行走延迟低的线路，下行走带宽大的线路（如 IPv6 优选节点）

# 将以下内容添加到客户端 outbound 的 streamSettings.xhttpSettings 中

"extra": {
  "downloadSettings": {
    "address": "downlink.example.com",        # ← 修改为你的下行域名或 IP
    "port": 443,
    "network": "xhttp",
    "security": "tls",
    "tlsSettings": {
      "serverName": "downlink.example.com",    # ← 下行域名（用于 SNI）
      "alpn": ["h2"],
      "fingerprint": "chrome",
      "allowInsecure": false
    },
    "xhttpSettings": {
      "path": "$path",                         # ← 必须和上行路径完全相同
      "mode": "auto"
    },
    "sockopt": {
      "mark": 255                              # 可选：用于策略路由（如 Linux）
    }
  }
}

# 实际使用示例（假设你有 IPv6 优选节点 ipv6.cloudflare.com）：
"extra": {
  "downloadSettings": {
    "address": "ipv6.cloudflare.com",
    "port": 443,
    "network": "xhttp",
    "security": "tls",
    "tlsSettings": {
      "serverName": "${domain_list[2]}",
      "alpn": ["h2"],
      "fingerprint": "chrome"
    },
    "xhttpSettings": {
      "path": "$path"
    }
  }
}

# 使用提示：
# • 上行自动走当前服务器（你填的 ${domain_list[2]}）
# • 下行走你配置的 downloadSettings 地址
# • 下行默认使用 TLS H2，支持 IPv6 地址或仅含 AAAA 记录的域名
# • 适合：上行优选低延迟 IP，下行优选高带宽 IPv6
# • 不影响 REALITY 和 Trojan 协议

EOF
    
    # DNS 配置说明
    cat >> "$share_file" << EOF
# ==================== DNS 配置说明 ====================

需要配置以下DNS解析:

1. REALITY (直连):
   ${domain_list[0]}  →  A记录  →  YOUR_SERVER_IP

2. Trojan (可选CDN):
   直连方式:
   ${domain_list[1]}  →  A记录  →  YOUR_SERVER_IP
   
   CDN方式:
   ${domain_list[1]}  →  CNAME  →  your-cdn-domain.com

3. XHTTP (可选CDN):
   直连方式:
   ${domain_list[2]}  →  A记录  →  YOUR_SERVER_IP
   
   CDN方式:
   ${domain_list[2]}  →  CNAME  →  your-cdn-domain.com

注意:
  - REALITY 必须直连,不能过CDN
  - Trojan 和 XHTTP 可以直连,也可以过CDN
  - 如果三个都用同一个域名,只能直连
  - 推荐使用不同子域名区分不同协议

EOF
    
    chmod 600 "$share_file"
    green "分享链接已保存到: $share_file"
}

# 生成二维码
generate_qrcode()
{
    if ! command -v qrencode &> /dev/null; then
        yellow "qrencode 未安装,跳过二维码生成"
        return 0
    fi
    
    local qr_dir="${nginx_prefix}/qrcodes"
    mkdir -p "$qr_dir"
    
    # 读取订阅token
    local token_file="${nginx_prefix}/sub_token.txt"
    if [ ! -f "$token_file" ]; then
        red "订阅token文件不存在,请先生成订阅"
        return 1
    fi
    
    local sub_token=$(cat "$token_file")
    local main_domain="${domain_list[0]}"
    local sub_url="https://${main_domain}/subs/${sub_token}"
    
    echo
    tyblue "==================== 订阅二维码 ===================="
    echo
    
    # 生成订阅URL的二维码
    if qrencode -o "${qr_dir}/subscription.png" -s 10 -m 2 "$sub_url" 2>/dev/null; then
        green "✓ 订阅二维码已生成"
        echo
        tyblue "订阅地址: $sub_url"
        tyblue "二维码位置: ${qr_dir}/subscription.png"
        echo
        purple "使用方法:"
        purple "  1. 在客户端中选择 '从二维码导入订阅'"
        purple "  2. 或手动添加订阅地址"
        purple "  3. 订阅包含所有三个协议配置"
        echo
        
        # 同时生成终端显示的二维码(如果支持)
        tyblue "终端二维码(可直接扫描):"
        echo
        qrencode -t ANSIUTF8 "$sub_url" 2>/dev/null || tyblue "  (终端不支持UTF8二维码显示)"
        echo
    else
        red "订阅二维码生成失败"
        return 1
    fi
    
    # 可选:也生成单个协议的二维码
    if ask_if "是否同时生成各协议的单独二维码?[y/n]"; then
        echo
        tyblue "生成单独协议二维码..."
        
        local count=0
        
        # REALITY 二维码
        local link=$(generate_vless_share_link 1)
        if qrencode -o "${qr_dir}/reality.png" -s 10 -m 2 "$link" 2>/dev/null; then
            ((count++)) || true
            green "  ✓ REALITY: ${qr_dir}/reality.png"
        fi
        
        # Trojan 二维码
        local link=$(generate_trojan_share_link)
        if qrencode -o "${qr_dir}/trojan.png" -s 10 -m 2 "$link" 2>/dev/null; then
            ((count++)) || true
            green "  ✓ Trojan:  ${qr_dir}/trojan.png"
        fi
        
        # XHTTP 二维码
        local link=$(generate_vless_share_link 3)
        if qrencode -o "${qr_dir}/xhttp.png" -s 10 -m 2 "$link" 2>/dev/null; then
            ((count++)) || true
            green "  ✓ XHTTP:   ${qr_dir}/xhttp.png"
        fi
        
        echo
        if [ $count -gt 0 ]; then
            green "所有二维码已生成到: $qr_dir"
        fi
    fi
    
    echo
    yellow "提示:"
    yellow "  - 推荐使用订阅方式,可自动更新配置"
    yellow "  - 单个协议二维码适合临时分享"
    yellow "  - 请妥善保管订阅地址,避免泄露"
}


urlencode()
{
    local string="${1:-}"
    local strlen=${#string}
    local encoded=""
    local pos c o
    
    for (( pos=0 ; pos<strlen ; pos++ )); do
        c=${string:$pos:1}
        case "$c" in
            [-_.~a-zA-Z0-9] ) 
                o="${c}" 
                ;;
            * )
                printf -v o '%%%02x' "'$c"
                ;;
        esac
        encoded+="${o}"
    done
    echo "${encoded}"
}

install_common_tools()
{
    green "正在安装常用工具..."
    
    # 定义需要安装的工具列表
    local tools=()
    
    # qrencode - 用于生成二维码
    if ! command -v qrencode &> /dev/null; then
        tools+=('qrencode')
    fi
    
    # jq - 用于JSON处理
    if ! command -v jq &> /dev/null; then
        tools+=('jq')
    fi
    
    # socat - 用于socket转发(备用)
    if ! command -v socat &> /dev/null; then
        tools+=('socat')
    fi
    
    # xxd - 用于十六进制处理(通常已安装)
    if ! command -v xxd &> /dev/null; then
        if [[ "$release" == "ubuntu" ]] || [[ "$release" == "debian" ]] || [ $release == "deepin" ] || [[ "$release" == "other-debian" ]]; then
            tools+=('xxd')
        else
            tools+=('vim-common')  # RedHat系的xxd在vim-common包中
        fi
    fi
    
    # 如果有需要安装的工具
    if [ ${#tools[@]} -gt 0 ]; then
        tyblue "需要安装的工具: ${tools[*]}"
        install_dependence "${tools[@]}"
        green "常用工具安装完成"
    else
        green "常用工具已全部安装"
    fi
}




#开始菜单
start_menu()
{
    # ========== 重新检测安装状态 ==========
    # 每次进入主菜单时都检测一次安装状态
    [ -e $nginx_config ] && nginx_is_installed=1 || nginx_is_installed=0
    [ -e ${php_prefix}/php-fpm.service.default ] && php_is_installed=1 || php_is_installed=0
    [ -e ${cloudreve_prefix}/cloudreve.db ] && cloudreve_is_installed=1 || cloudreve_is_installed=0
    [ -e /usr/local/bin/xray ] && xray_is_installed=1 || xray_is_installed=0
    ([ $xray_is_installed -eq 1 ] && [[ $nginx_is_installed -eq 1 ]]) && is_installed=1 || is_installed=0
    # ======================================

    local xray_status
    [ $xray_is_installed -eq 1 ] && xray_status="\\033[32m已安装" || xray_status="\\033[31m未安装"
    systemctl -q is-active xray && xray_status+="                \\033[32m运行中" || xray_status+="                \\033[31m未运行"
    
    local nginx_status
    [[ $nginx_is_installed -eq 1 ]] && nginx_status="\\033[32m已安装" || nginx_status="\\033[31m未安装"
    systemctl -q is-active nginx && nginx_status+="                \\033[32m运行中" || nginx_status+="                \\033[31m未运行"
    
    local php_status
    [[ $php_is_installed -eq 1 ]] && php_status="\\033[32m已安装" || php_status="\\033[31m未安装"
    systemctl -q is-active php-fpm && php_status+="                \\033[32m运行中" || php_status+="                \\033[31m未运行"
    
    local cloudreve_status
    [ $cloudreve_is_installed -eq 1 ] && cloudreve_status="\\033[32m已安装" || cloudreve_status="\\033[31m未安装"
    systemctl -q is-active cloudreve && cloudreve_status+="                \\033[32m运行中" || cloudreve_status+="                \\033[31m未运行"
    
    tyblue "------------------------ Xray-REALITY+Web 一键安装脚本 ------------------------"
    echo
    tyblue "           Xray   ：           ${xray_status}"
    echo
    tyblue "           Nginx  ：           ${nginx_status}"
    echo
    tyblue "           php    ：           ${php_status}"
    echo
    tyblue "        Cloudreve ：           ${cloudreve_status}"
    echo
    tyblue "       官网：https://github.com/ywm/Xray-script"
    echo
    tyblue "----------------------------------注意事项----------------------------------"
    yellow " 1. 此脚本需要一个解析到本服务器的域名（推荐使用 Cloudflare 托管）"
    yellow " 2. 脚本默认安装三个协议：REALITY、Trojan、XHTTP"
    yellow " 3. 使用泛域名证书，支持所有子域名"
    green  " 4. 建议在纯净的系统上使用此脚本"
    tyblue "----------------------------------------------------------------------------"
    echo
    echo
    tyblue " -----------安装/更新/卸载-----------"
    if [[ $is_installed -eq 0 ]]; then
        green  "   1. 安装Xray-REALITY+Web (三协议)"
    else
        green  "   1. 重新安装Xray-REALITY+Web"
    fi
    purple "         默认安装：REALITY + Trojan + XHTTP"
    green  "   2. 更新Xray-REALITY+Web"
    tyblue "   3. 检查更新/更新脚本"
    tyblue "   4. 更新系统组件"
    tyblue "   5. 安装/更新bbr"
    purple "         包含：bbr2/bbrplus/bbr魔改版/暴力bbr魔改版/锐速"
    tyblue "   6. 安装/更新php"
    tyblue "   7. 更新Nginx"
    tyblue "   8. 更新Cloudreve"
    tyblue "   9. 更新Xray"
    red    "  10. 卸载Xray-REALITY+Web"
    red    "  11. 卸载php"
    red    "  12. 卸载Cloudreve"
    echo
    tyblue " --------------启动/停止-------------"
    tyblue "  13. 启动/重启Xray-REALITY+Web"
    tyblue "  14. 停止Xray-REALITY+Web"
    echo
    tyblue " ----------------管理----------------"
    tyblue "  15. 查看配置信息"
    tyblue "  16. 重置域名"
    purple "         将删除所有域名配置，重新配置三个协议的域名"
    tyblue "  17. 修改伪装网站类型"
    tyblue "  18. 重新安装Cloudreve"
    purple "         将删除所有Cloudreve网盘的文件和帐户信息"
    tyblue "  19. 修改id[UUID/密码]"
    tyblue "  20. 修改XHTTP的path"
    tyblue "  21. 修改REALITY配置"
    tyblue "  22. 管理Xray配置"
    purple "         查看/验证/备份多文件配置，管理用户自定义配置"
    tyblue "  23. 修改XHTTP优选域名/IP"
    purple "         修改CDN优选域名，无需重置域名/证书"
    echo
    tyblue " ----------------其它----------------"
    tyblue "  24. 精简系统"
    purple "         删除不必要的系统组件"
    tyblue "  25. 修复退格键问题"
    tyblue "  26. 修改dns"
    tyblue "  27. 管理Geo数据库更新"
    purple "         手动/定时更新 geosite、geoip 及 GeoLite2-Country.mmdb"
    yellow "  0. 退出脚本"
    echo
    echo
    
    local choice=""
    while [[ ! "$choice" =~ ^(0|[1-9][0-9]*)$ ]] || ((choice>27))
    do
        read -p "您的选择是：" choice
    done
    
    # 权限检查
    if (( choice==2 || (7<=choice&&choice<=9) || choice==13 || (15<=choice&&choice<=23) || choice==27 )) && [[ $is_installed -eq 0 ]]; then
        red "请先安装Xray-REALITY+Web！"
        return 1
    fi
    if (( 17<=choice&&choice<=18 )) && ! (systemctl -q is-active nginx && systemctl -q is-active xray); then
        red "请先启动Xray-REALITY+Web！"
        return 1
    fi
    
    # 执行对应功能
    case $choice in
        1)
            install_update_xray_tls_web
            ;;
        2)
            [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
            check_important_dependence_installed ca-certificates ca-certificates
            check_important_dependence_installed wget wget
            ask_update_script_force
            bash "${BASH_SOURCE[0]}" --update
            ;;
        3)
            [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
            check_important_dependence_installed ca-certificates ca-certificates
            check_important_dependence_installed wget wget
            ask_update_script
            ;;
        4)
            [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
            check_important_dependence_installed tzdata tzdata
            get_system_info
            check_ssh_timeout
            check_important_dependence_installed "procps" "procps-ng"
            doupdate
            green "更新完成！"
            ;;
        5)
            [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
            check_important_dependence_installed ca-certificates ca-certificates
            check_important_dependence_installed wget wget
            check_important_dependence_installed "procps" "procps-ng"
            enter_temp_dir
            install_bbr
            $apt_no_install_recommends -y -f install
            cd /
            rm -rf "$temp_dir"
            ;;
        6)
            install_check_update_update_php
            ;;
        7)
            check_update_update_nginx
            ;;
        8)
            if [ $cloudreve_is_installed -eq 0 ]; then
                red "请先安装Cloudreve！"
                tyblue "在 修改伪装网站类型/重置域名 里选择Cloudreve"
                return 1
            fi
            [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
            check_SELinux
            install_web_dependence "1"
            ask_update_script_force
            enter_temp_dir
            update_cloudreve
            cd /
            rm -rf "$temp_dir"
            green "Cloudreve更新完成！"
            ;;
        9)
            [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
            check_SELinux
            check_important_dependence_installed ca-certificates ca-certificates
            check_important_dependence_installed curl curl
            install_update_xray || return 1
            green "Xray更新完成！"
            ;;
        10)
            ask_if "确定要删除吗?[y/n]" || return 0
            [ "$dnf" == "yum" ] && check_important_dependence_installed "" "yum-utils"
            check_important_dependence_installed ca-certificates ca-certificates
            check_important_dependence_installed curl curl
            remove_xray
            remove_nginx --purge
            remove_php
            remove_cloudreve
            $HOME/.acme.sh/acme.sh --uninstall 2>/dev/null
            rm -rf $HOME/.acme.sh
            (crontab -l 2>/dev/null | grep -Fv "# xray-geodata-auto-update" || true) | crontab - 2>/dev/null || true
            rm -f /usr/local/bin/update-xray-geodata.sh /var/log/xray-geodata-update.log
            green "删除完成！"
            ;;
        11)
            get_config_info
            [[ $is_installed -eq 1 ]] && [ "${pretend_list[0]}" == "2" ] && red "当前正在使用php" && return 1
            ask_if "确定要删除php吗?[y/n]" || return 0
            remove_php && green "删除完成！"
            ;;
        12)
            get_config_info
            [[ $is_installed -eq 1 ]] && [ "${pretend_list[0]}" == "1" ] && red "当前正在使用Cloudreve" && return 1
            ask_if "确定要删除cloudreve吗?[y/n]" || return 0
            remove_cloudreve && green "删除完成！"
            ;;
        13)
            restart_xray_tls_web
            ;;
        14)
            safe_stop xray nginx
            [[ $php_is_installed -eq 1 ]] && safe_stop php-fpm
            [ $cloudreve_is_installed -eq 1 ] && safe_stop cloudreve
            green "已停止！"
            ;;
        15)
            get_config_info
            print_config_info
            ;;
        16)
            reinit_domain
            ;;
        17)
            change_pretend
            ;;
        18)
            reinstall_cloudreve
            ;;
        19)
            change_xray_id
            ;;
        20)
            change_xray_path
            ;;
        21)
            change_reality_config
            ;;
        22)
            view_xray_merged_config
            ;;
        23)
            change_xhttp_cdn_domain
            ;;
        24)
            simplify_system
            ;;
        25)
            repair_tuige
            ;;
        26)
            change_dns
            ;;
        27)
            manage_geodata_update
            ;;
        0)
            exit 0
            ;;
    esac
}

if [ "${1:-}" == "--update" ]; then
    update=1
    install_update_xray_tls_web
else
    update=0
    start_menu
fi


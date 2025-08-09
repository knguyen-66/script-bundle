#!/bin/bash

# set -ex

declare -a SOURCE_IP_LIST
declare -A SOURCE_IP_USERNAMES
declare -A SOURCE_IP_PASSWORDS

declare -a TARGET_IP_LIST

read_cfg_file() {
    local cfg_dir=$1
    local regex_separator=""
    local regex_source=""
    local regex_target=""
    
    while IFS= read -r line; do
        ! [[ $line =~ ^[^#[:space:]]*$ ]] || [[ -z $line ]] && continue     # a command or empty line
        # 3 cases: SEPARATOR, SOURCE_x, TARGET_x
        if [[ $line =~ ^SEPARATOR.*=(.*)$ ]]; then
            regex_separator="${BASH_REMATCH[1]}"
            if [[ $regex_separator == "TAB" ]]; then
                regex_separator=$'\t'
            elif [[ $regex_separator == "SPACE" ]]; then
                regex_separator=" "
            elif [[ $regex_separator =~ [\\|\||\$|\^] ]]; then  # some common anchors
                regex_separator="\\"$regex_separator
            fi
            regex_source="^SOURCE.*=(.*)${regex_separator}(.*)${regex_separator}(.*)\$"
            regex_target="^TARGET.*=(.*)\$"
        elif [[ $line =~ $regex_source ]]; then
            echo "reading source"
            echo "Source IP: ${BASH_REMATCH[1]}"
            echo "Username: ${BASH_REMATCH[2]}"
            echo "Password: ${BASH_REMATCH[3]}"
            SOURCE_IP_LIST+=("${BASH_REMATCH[1]}")
            SOURCE_IP_USERNAMES["${BASH_REMATCH[1]}"]="${BASH_REMATCH[2]}"
            SOURCE_IP_PASSWORDS["${BASH_REMATCH[1]}"]="${BASH_REMATCH[3]}"
        elif [[ $line =~ $regex_target ]]; then
            TARGET_IP_LIST+=("${BASH_REMATCH[1]}")
        else
            echo "Invalid configuration file"
        fi
    done <$cfg_dir
}

sanity_check() {
    if [[ $EUID -ne 0 ]]; then
        echo "This script must be run as root or with sudo privileges"
        exit 1
    fi
    if [[ ${#TARGET_IP_LIST[@]} -eq 0 ]]; then
        echo "Target IP list is empty"
        exit 1
    fi
    if [[ ${#SOURCE_IP_LIST[@]} -eq 0 ]]; then
        echo "Source IP list is empty"
        exit 1
    fi
}

install_dependencies() {
    local -A osInfo;
    osInfo[/etc/redhat-release]=yum
    osInfo[/etc/arch-release]=pacman
    osInfo[/etc/gentoo-release]=emerge
    osInfo[/etc/SuSE-release]=zypp
    osInfo[/etc/debian_version]=apt-get
    osInfo[/etc/alpine-release]=apk

    for f in ${!osInfo[@]}; do
        if [[ -f $f ]]; then
            # echo "Package manager: ${osInfo[$f]}"
            eval "${osInfo[$f]}" install -y sshpass
        fi
    done
}

check_connection() {
    local ip=$1
    local command=$2
    eval "sshpass -p ${SOURCE_IP_PASSWORDS[${ip}]} ssh -o StrictHostKeyChecking=no ${SOURCE_IP_USERNAMES[${ip}]}@${ip} \"${command}\""
    return $?
}

# ------

while [[ $# -gt 0 ]]; do
    case "$1" in
        -s|--source)
            while [[ -n $2 && $2 != -* ]]; do
                SOURCE_IP_LIST+=("$2")
                read -p "Enter username for $2: " username
                SOURCE_IP_USERNAMES[$2]="$username"
                read -s -p "Enter password for $2: " password; echo
                SOURCE_IP_PASSWORDS[$2]="$password"
                shift
            done
            ;;
        -t|--target)
            while [[ -n $2 && $2 != -* ]]; do
                TARGET_IP_LIST+=("$2")
                shift
            done
            ;;
        -c|--config)
            if [[ -e $2 ]]; then
                read_cfg_file $2
                shift
            fi
            ;;
        -h|--help)
            echo "Usage: $0 [options]"
            echo "Options:"
            echo "  -t, --target <ip1> <ip2> ... <ipN>  Target IP list"
            echo "  -s, --source <ip1> <ip2> ... <ipN>  Source IP list (need interactive input for username and password)"
            echo "  -c, --config <file>                 Read configuration from file"
            echo "  -h, --help                          Display this help message"
            exit 0
            ;;
    esac
    shift
done

sanity_check

echo "Target IP List: ${TARGET_IP_LIST[@]}"
echo "Source IP List: ${SOURCE_IP_LIST[@]}"
echo "Source IP Usernames: ${SOURCE_IP_USERNAMES[@]}"
echo "Source IP Passwords: ${SOURCE_IP_PASSWORDS[@]}"

for (( i=1; i<${#SOURCE_IP_LIST[@]}; i++ )); do
    echo "Source IP: ${SOURCE_IP_LIST[$i]}"
    echo "Username:" ${SOURCE_IP_USERNAMES[${SOURCE_IP_LIST[$i]}]}
    echo "Password:" ${SOURCE_IP_PASSWORDS[${SOURCE_IP_LIST[$i]}]}
done

install_dependencies

# for ip in $SOURCE_IP_LIST; do
#     echo "Scanning $ip"
#     check_connection $ip SOURCE_IP_USERNAMES[$ip] SOURCE_IP_PASSWORDS[$ip]
#     [[ $? -eq 0 ]] && echo "Connection successful" || echo "Connection failed"
# done

full_command="ping -c 2 ${TARGET_IP_LIST[0]}"
for (( i=1; i<${#TARGET_IP_LIST[@]}; i++ )); do
    full_command="${full_command}; ping -c 2 ${TARGET_IP_LIST[$i]}"
done

for (( i=1; i<${#SOURCE_IP_LIST[@]}; i++ )); do
    check_connection ${SOURCE_IP_LIST[$i]} $full_command
done

# check_connection ${SOURCE_IP_LIST[0]} $full_command
# echo $?
eval $full_command | grep -E "PING|64 bytes from|packets transmitted|rtt" | awk '{print $0}'

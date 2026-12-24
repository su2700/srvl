#!/usr/bin/env bash
# Standalone command generator. Runs no servers or file transfers itself.
set -euo pipefail

usage() {
  printf '%s\n' \
    'Usage: bash remote_fetch.sh [--ip HOST] [--port PORT] [--file PATH] [--os linux|windows]' \
    '' \
    'Generate remote-serve and local-download command pairs.' \
    'Omit options to enter the missing values interactively.' \
    '' \
    '  --ip HOST       Remote IP address or hostname' \
    '  --port PORT     Remote listening port (default: 8000)' \
    '  --file PATH     Full path to the remote file' \
    '  --os OS         Remote OS: linux or windows' \
    '  -h, --help      Show this help' \
    '' \
    'Local requirements: Bash 4+. No Python or companion files required.' \
    'Generated commands require the indicated tools on the machine where you run them.'
}

die() { printf 'Error: %s\n' "$*" >&2; exit 2; }

prompt() {
  local label="$1" default="${2:-}"
  printf '\n%s' "$label" >&2
  if [[ -n "$default" ]]; then printf ' [Enter for %s]' "$default" >&2; fi
  printf ': ' >&2
  IFS= read -r REPLY || die 'Input ended before all required values were provided.'
  REPLY="${REPLY:-$default}"
}

valid_port() {
  [[ "$1" =~ ^[0-9]{1,5}$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 ))
}

# Quote generated commands without executing or evaluating user input.
sh_quote() { local value="${1//\'/\'\\\'\'}"; printf "'%s'" "$value"; }
ps_quote() { local value="${1//\'/\'\'}"; printf "'%s'" "$value"; }
cmd_quote() { printf '"%s"' "$1"; }
url_encode() {
  local LC_ALL=C value="$1" char hex i
  for ((i=0; i<${#value}; i++)); do
    char="${value:i:1}"
    case "$char" in
      [a-zA-Z0-9.~_-]) printf '%s' "$char" ;;
      *) printf -v hex '%02X' "'$char"; printf '%%%s' "$hex" ;;
    esac
  done
}

option() { printf '\n  %s\n    %s\n' "$1" "$2"; }

remote_ip='' port='' remote_filepath='' remote_os=''
while (( $# )); do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --ip|--port|--file|--os)
      (( $# >= 2 )) || die "Missing value for $1"
      [[ -n "$2" && "$2" != --* ]] || die "Missing value for $1"
      case "$1" in
        --ip) remote_ip="$2" ;; --port) port="$2" ;;
        --file) remote_filepath="$2" ;; --os) remote_os="$2" ;;
      esac
      shift 2 ;;
    --ip=*) remote_ip="${1#*=}"; [[ -n "$remote_ip" ]] || die 'Missing value for --ip'; shift ;;
    --port=*) port="${1#*=}"; [[ -n "$port" ]] || die 'Missing value for --port'; shift ;;
    --file=*) remote_filepath="${1#*=}"; [[ -n "$remote_filepath" ]] || die 'Missing value for --file'; shift ;;
    --os=*) remote_os="${1#*=}"; [[ -n "$remote_os" ]] || die 'Missing value for --os'; shift ;;
    *) die "Unknown argument: $1" ;;
  esac
done

if (( BASH_VERSINFO[0] < 4 )); then die 'Bash 4 or newer is required.'; fi
if [[ -n "$port" ]]; then valid_port "$port" || die 'Port must be from 1 to 65535.'; fi
if [[ -n "$remote_os" && "$remote_os" != linux && "$remote_os" != windows ]]; then
  die '--os must be linux or windows.'
fi

printf '\nRemote Fetch — standalone Bash\nGenerate remote-serve + local-download command pairs\n'
if [[ -z "$remote_ip" ]]; then
  prompt 'Remote machine IP / hostname'
  remote_ip="$REPLY"
fi
[[ -n "$remote_ip" ]] || die 'IP address is required.'
while [[ -z "$port" ]]; do
  prompt 'Port to host on the remote' 8000
  if valid_port "$REPLY"; then port="$REPLY"; else printf 'Invalid port. Enter 1-65535.\n' >&2; fi
done
port="$((10#$port))"
if [[ -z "$remote_filepath" ]]; then
  prompt 'Full path to file on remote'
  remote_filepath="$REPLY"
fi
[[ -n "$remote_filepath" ]] || die 'File path is required.'
while [[ -z "$remote_os" ]]; do
  printf '\nTarget machine OS:\n  [1] Linux / Unix\n  [2] Windows\n' >&2
  prompt 'Enter number'
  case "$REPLY" in
    1) remote_os=linux ;; 2) remote_os=windows ;;
    *) printf 'Invalid selection. Enter 1 or 2.\n' >&2 ;;
  esac
done
for value in "$remote_ip" "$remote_filepath"; do
  [[ "$value" != *$'\n'* && "$value" != *$'\r'* ]] || die 'Inputs must be a single line.'
done
[[ "$remote_ip" != -* && "$remote_ip" != *[[:space:]/]* ]] || die 'Enter an IP address or hostname, without a scheme or path.'

if [[ "$remote_os" == windows ]]; then
  normalized_path="${remote_filepath//\\//}"
  [[ "$remote_filepath" != *'"'* ]] || die 'Windows file paths cannot contain double quotes.'
else
  normalized_path="$remote_filepath"
fi
if [[ "$normalized_path" == */* ]]; then
  remote_filename="${normalized_path##*/}"
  remote_dir="${normalized_path%/*}"
  remote_dir="${remote_dir:-/}"
  if [[ "$remote_os" == windows ]]; then
    remote_dir="${remote_dir//\//\\}"
    [[ "$remote_dir" != ?: ]] || remote_dir+='\'
  fi
else
  remote_dir=.
  remote_filename="$normalized_path"
fi
[[ -n "$remote_filename" && "$remote_filename" != . && "$remote_filename" != .. ]] || die 'Specify a file, not a directory.'

q_dir="$(sh_quote "$remote_dir")"
q_filename="$(sh_quote "$remote_filename")"
ps_dir="$(ps_quote "$remote_dir")"
ps_filename="$(ps_quote "$remote_filename")"
url_host="$remote_ip"
if [[ "$url_host" == *:* && "$url_host" != \[*\] ]]; then url_host="[$url_host]"; fi
encoded_filename="$(url_encode "$remote_filename")"
http_url="http://$url_host:$port/$encoded_filename"
ftp_url="ftp://$url_host:$port/$encoded_filename"

printf '\nSTEP 1 — Run on the REMOTE machine\n(Pick one based on the tools available.)\n'
if [[ "$remote_os" == linux ]]; then
  option 'Python3 HTTP (built-in)' "cd -- $q_dir && python3 -m http.server $port"
  option 'Python2 HTTP (built-in)' "cd -- $q_dir && python2 -m SimpleHTTPServer $port"
  option 'PHP HTTP (if installed)' "cd -- $q_dir && php -S 0.0.0.0:$port"
  option 'Ruby HTTP (if installed)' "cd -- $q_dir && ruby -run -e httpd . -p $port"
  option 'Busybox HTTP (if installed)' "cd -- $q_dir && busybox httpd -f -p $port"
  option 'Netcat (Raw TCP)' "cd -- $q_dir && nc -lp $port < $q_filename"
  option 'Python3 FTP (requires pyftpdlib)' "python3 -m pyftpdlib -p $port -d $q_dir"
  option 'Impacket SMB (requires impacket; port 445)' "impacket-smbserver -smb2support loot $q_dir"
else
  cmd_dir="$(cmd_quote "$remote_dir")"
  cmd_filename="$(cmd_quote "$remote_filename")"
  option 'Python3 HTTP (CMD; if installed)' "cd /d $cmd_dir && python -m http.server $port"
  option 'PHP HTTP (CMD; if installed)' "cd /d $cmd_dir && php -S 0.0.0.0:$port"
  # A literal template keeps PowerShell variables out of Bash expansion.
  # Serve the selected file only; URL paths never become filesystem paths.
  IFS= read -r ps_http <<'POWERSHELL'
$l=[Net.Sockets.TcpListener]%s;$l.Start();try{while($true){$c=$l.AcceptTcpClient();try{$s=$c.GetStream();$b=New-Object byte[] 4096;$n=$s.Read($b,0,$b.Length);$req=[Text.Encoding]::ASCII.GetString($b,0,$n);$path=[Uri]::UnescapeDataString(($req.Split(' ')[1].Split('?')[0]));$f=Join-Path %s %s;if($path -ceq ('/'+%s) -and (Test-Path -LiteralPath $f -PathType Leaf)){$data=[IO.File]::ReadAllBytes($f);$h="HTTP/1.1 200 OK`r`nContent-Length: $($data.Length)`r`nConnection: close`r`n`r`n";$hb=[Text.Encoding]::ASCII.GetBytes($h);$s.Write($hb,0,$hb.Length);$s.Write($data,0,$data.Length)}else{$hb=[Text.Encoding]::ASCII.GetBytes("HTTP/1.1 404 Not Found`r`nContent-Length: 0`r`nConnection: close`r`n`r`n");$s.Write($hb,0,$hb.Length)}}finally{$c.Close()}}}finally{$l.Stop()}
POWERSHELL
  printf -v ps_http "$ps_http" "$port" "$ps_dir" "$ps_filename" "$ps_filename"
  option 'PowerShell HTTP (No-Admin)' "$ps_http"
  netcat_cmd=".\nc64.exe -lp $port < $cmd_filename"
  option 'Netcat (PowerShell; binary-safe CMD redirection)' "Set-Location -LiteralPath $ps_dir; cmd /c $(ps_quote "$netcat_cmd")"
  option 'Netcat (CMD fallback)' "cd /d $cmd_dir && .\nc64.exe -lp $port < $cmd_filename"
  option 'Native SMB Share (Admin; port 445)' "New-SmbShare -Name 'loot' -Path $ps_dir -FullAccess 'Everyone'"
fi

printf '\nSTEP 2 — Run on YOUR (local) machine\n'
printf '\nHTTP Options:\n'
option wget "wget -q --show-progress -O $q_filename $(sh_quote "$http_url")"
option curl "curl -fsSL $(sh_quote "$http_url") -o $q_filename"
printf '\nNetcat Options:\n'
option netcat "nc $(sh_quote "$remote_ip") $port > $q_filename"
printf '\nSMB Options (uses port 445, not the HTTP/Netcat port):\n'
smb_filename="${remote_filename//\\/\\\\}"
smb_filename="${smb_filename//\"/\\\"}"
smb_get="get \"$smb_filename\" \"$smb_filename\""
option smbclient "smbclient $(sh_quote "//$url_host/loot") -c $(sh_quote "$smb_get")"
option mount "sudo mount -t cifs $(sh_quote "//$url_host/loot") /mnt -o guest && cp -- $(sh_quote "/mnt/$remote_filename") ."
if [[ "$remote_os" == linux ]]; then
  printf '\nFTP Options:\n'
  option 'wget (ftp)' "wget --no-passive-ftp $(sh_quote "$ftp_url") -O $q_filename"
  option 'curl (ftp)' "curl -u anonymous:anonymous $(sh_quote "$ftp_url") -o $q_filename"
fi
printf '\nRemote:     %s:%s\nFile:       %s\nLocal save: ./%s\n\n' "$remote_ip" "$port" "$remote_filepath" "$remote_filename"

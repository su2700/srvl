#!/usr/bin/env bash
# probe_port.sh
# Standalone utility to determine which ports on this host are reachable from a target machine.
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

INTERFACE=""
PORTS_CSV="80,443,8080,8443,8000,21,9001"

usage() {
  cat <<EOF
Usage: $0 [-i <interface>] [-p <port1,port2,...>]

Options:
  -i, --interface <iface>   Network interface to listen on (e.g., tun0, eth0)
  -p, --ports <ports>       Comma-separated ports to test (default: $PORTS_CSV)
  -h, --help                Show this help message

Examples:
  sudo $0                   # Interactive interface selection, test common ports
  sudo $0 -i tun0           # Test common ports on tun0
  sudo $0 -i tun0 -p 80,443,8080,9001
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -i|--interface)
      INTERFACE="${2:-}"
      shift 2
      ;;
    -p|--ports)
      PORTS_CSV="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo -e "${RED}🚨 ERROR: Unknown argument: $1${NC}" >&2
      usage
      exit 1
      ;;
  esac
done

get_ip() {
  ip -4 addr show "$1" 2>/dev/null | awk '/inet / {print $2}' | cut -d/ -f1 | head -n 1
}

# Select interface
if [[ -n "$INTERFACE" ]]; then
  LOCAL_IP="$(get_ip "$INTERFACE")"
  if [[ -z "$LOCAL_IP" ]]; then
    echo -e "${RED}🚨 ERROR: No IPv4 address found on interface '$INTERFACE'.${NC}" >&2
    exit 1
  fi
else
  mapfile -t IFACES < <(ip -o -4 addr show | awk '{print $2}' | grep -v '^lo$' | sort -u)
  if [[ ${#IFACES[@]} -eq 0 ]]; then
    echo -e "${RED}🚨 ERROR: No active network interfaces with IPv4 addresses found.${NC}" >&2
    exit 1
  fi

  echo -e "${YELLOW}🌐 Select an interface:${NC}"
  default_idx=""
  for i in "${!IFACES[@]}"; do
    ip_addr="$(get_ip "${IFACES[$i]}")"
    if [[ "${IFACES[$i]}" == "tun0" ]]; then
      default_idx=$((i + 1))
    fi
    echo -e "  [${CYAN}$((i + 1))${NC}] ${BOLD}${IFACES[$i]}${NC} ($ip_addr)"
  done
  echo

  while true; do
    if [[ -n "$default_idx" ]]; then
      echo -ne "${YELLOW}👉 Enter number [Enter for $default_idx (tun0)]: ${NC}"
    else
      echo -ne "${YELLOW}👉 Enter number to select interface: ${NC}"
    fi
    read -r iface_idx
    iface_idx="${iface_idx:-$default_idx}"
    if [[ "$iface_idx" =~ ^[0-9]+$ ]] && (( iface_idx >= 1 && iface_idx <= ${#IFACES[@]} )); then
      INTERFACE="${IFACES[$((iface_idx - 1))]}"
      LOCAL_IP="$(get_ip "$INTERFACE")"
      break
    fi
    echo -e "${RED}❌ Invalid selection. Try again.${NC}"
  done
fi

# Parse and validate ports
IFS=',' read -ra RAW_PORTS <<< "$PORTS_CSV"
PORTS=()
for p in "${RAW_PORTS[@]}"; do
  p="${p//[[:space:]]/}"
  [[ -z "$p" ]] && continue
  if [[ ! "$p" =~ ^[0-9]{1,5}$ ]] || (( 10#$p < 1 || 10#$p > 65535 )); then
    echo -e "${RED}🚨 ERROR: Invalid port '$p'.${NC}" >&2
    exit 1
  fi
  PORTS+=("$((10#$p))")
done

if [[ ${#PORTS[@]} -eq 0 ]]; then
  echo -e "${RED}🚨 ERROR: No valid ports specified.${NC}" >&2
  exit 1
fi

MODE=""
ACTIVE_PORTS=()
if [[ "$EUID" -eq 0 ]] && command -v tcpdump >/dev/null 2>&1; then
  MODE="tcpdump"
  ACTIVE_PORTS=("${PORTS[@]}")
else
  MODE="python"
  if [[ "$EUID" -ne 0 ]]; then
    echo -e "${YELLOW}⚠️ Running without root: cannot use tcpdump or bind ports < 1024 (e.g. 80, 443, 21).${NC}"
    echo -e "${YELLOW}   Tip: Run with 'sudo $0 -i $INTERFACE' to test privileged ports too.${NC}\n"
  fi
  for p in "${PORTS[@]}"; do
    if (( p >= 1024 )) || [[ "$EUID" -eq 0 ]]; then
      ACTIVE_PORTS+=("$p")
    fi
  done
  if [[ ${#ACTIVE_PORTS[@]} -eq 0 ]]; then
    echo -e "${RED}🚨 ERROR: No testable ports >= 1024 in non-root mode. Run with sudo.${NC}" >&2
    exit 1
  fi
fi

PORTS_SPACE="${ACTIVE_PORTS[*]}"
PORTS_COMMA="$(IFS=','; echo "${ACTIVE_PORTS[*]}")"

echo -e "${GREEN}✅ Listening on ${BOLD}$INTERFACE${NC} (${GREEN}$LOCAL_IP${NC}) | Mode: ${CYAN}$MODE${NC}"
echo -e "${BLUE}🎯 Candidate ports:${NC} $PORTS_COMMA"
echo
echo -e "${BOLD}${BLUE}📋 Run ONE of the following on the target machine:${NC}"
echo -e "  ${CYAN}Linux (bash):${NC}"
echo "    for p in $PORTS_SPACE; do timeout 1 bash -c \"echo >/dev/tcp/$LOCAL_IP/\$p\" 2>/dev/null; done"
echo -e "  ${CYAN}Windows (PowerShell):${NC}"
echo "    $PORTS_COMMA | % { curl.exe -s -m 1 \"http://$LOCAL_IP:\$_\" | Out-Null }"
echo -e "  ${CYAN}Windows (CMD):${NC}"
echo "    for %p in ($PORTS_SPACE) do @curl.exe -s -m 1 http://$LOCAL_IP:%p >nul 2>&1"
echo -e "  ${CYAN}Windows (older OS without curl.exe, parallel Test-NetConnection):${NC}"
echo "    $PORTS_COMMA | % { Start-Job { param(\$p) Test-NetConnection $LOCAL_IP -Port \$p } -ArgumentList \$_ | Out-Null }"
echo
echo -e "${YELLOW}⏳ Waiting for target connections... Press Ctrl+C when done to see summary.${NC}"
echo

declare -A SEEN_PORTS=()
REACHABLE_ORDER=()

print_summary() {
  echo
  echo -e "${BOLD}${BLUE}📊 ========== Port Probe Summary ==========${NC}"
  if [[ ${#REACHABLE_ORDER[@]} -eq 0 ]]; then
    echo -e "${RED}❌ No reachable ports detected.${NC}"
    echo -e "${YELLOW}   Check target command output, firewall rules, or VPN IP ($LOCAL_IP).${NC}"
    return
  fi

  local blocked=()
  for p in "${ACTIVE_PORTS[@]}"; do
    if [[ -z "${SEEN_PORTS[$p]:-}" ]]; then
      blocked+=("$p")
    fi
  done

  echo -e "${GREEN}✅ Reachable ports:${NC} ${BOLD}${REACHABLE_ORDER[*]}${NC}"
  if [[ ${#blocked[@]} -gt 0 ]]; then
    echo -e "${RED}⛔ No packet seen on:${NC} ${blocked[*]}"
  fi

  local best_port="${REACHABLE_ORDER[0]}"
  for preferred in 80 443 8080 8443 9001; do
    if [[ -n "${SEEN_PORTS[$preferred]:-}" ]]; then
      best_port="$preferred"
      break
    fi
  done

  echo
  echo -e "${BOLD}${GREEN}🚀 Recommended command:${NC}"
  if (( best_port < 1024 )); then
    echo "  sudo ./serve_local.sh -i $INTERFACE -p $best_port"
  else
    echo "  ./serve_local.sh -i $INTERFACE -p $best_port"
  fi
  echo
}

STOP_REQUESTED=0
on_sigint() {
  STOP_REQUESTED=1
}
trap on_sigint INT TERM

if [[ "$MODE" == "tcpdump" ]]; then
  bpf_ports=""
  for p in "${ACTIVE_PORTS[@]}"; do
    if [[ -n "$bpf_ports" ]]; then
      bpf_ports+=" or "
    fi
    bpf_ports+="$p"
  done
  bpf="tcp[tcpflags] & tcp-syn != 0 and dst host $LOCAL_IP and dst port ($bpf_ports)"

  while IFS= read -r line; do
    if [[ "$line" =~ ^([0-9:.]+)[[:space:]]+IP[[:space:]]+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\.[0-9]+[[:space:]]+\>[[:space:]]+[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\.([0-9]+): ]]; then
      ts="${BASH_REMATCH[1]}"
      src_ip="${BASH_REMATCH[2]}"
      dst_port="${BASH_REMATCH[3]}"
      if [[ -z "${SEEN_PORTS[$dst_port]:-}" ]]; then
        SEEN_PORTS["$dst_port"]=1
        REACHABLE_ORDER+=("$dst_port")
        printf "  ${GREEN}[+] PORT %-5s${NC} <- %s (%s)\n" "$dst_port" "$src_ip" "$ts"
      fi
    fi
    [[ $STOP_REQUESTED -eq 1 ]] && break
  done < <(tcpdump -l -i "$INTERFACE" -nn -q "$bpf" 2>/dev/null || true)

  print_summary
else
  if ! command -v python3 >/dev/null 2>&1; then
    echo -e "${RED}🚨 ERROR: python3 is required for non-root port probing.${NC}" >&2
    exit 1
  fi

  while IFS= read -r line; do
    if [[ "$line" =~ ^REACHABLE[[:space:]]+([0-9]+)[[:space:]]+([^[:space:]]+)$ ]]; then
      dst_port="${BASH_REMATCH[1]}"
      src_ip="${BASH_REMATCH[2]}"
      if [[ -z "${SEEN_PORTS[$dst_port]:-}" ]]; then
        SEEN_PORTS["$dst_port"]=1
        REACHABLE_ORDER+=("$dst_port")
        printf "  ${GREEN}[+] PORT %-5s${NC} <- %s\n" "$dst_port" "$src_ip"
      fi
    else
      echo "  $line"
    fi
    [[ $STOP_REQUESTED -eq 1 ]] && break
  done < <(python3 -u -c "
import selectors, signal, socket, sys

ports = [int(x) for x in sys.argv[1].split(',')]
sel = selectors.DefaultSelector()
sockets = []

for p in ports:
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        s.bind(('0.0.0.0', p))
        s.listen(5)
        s.setblocking(False)
        sel.register(s, selectors.EVENT_READ, data=p)
        sockets.append(s)
    except OSError as e:
        print(f'WARN: Could not bind port {p}: {e}', flush=True)
        s.close()

if not sockets:
    sys.exit(1)

running = True
def stop(*_):
    global running
    running = False
signal.signal(signal.SIGINT, stop)
signal.signal(signal.SIGTERM, stop)

while running:
    for key, _ in sel.select(timeout=0.5):
        conn, addr = key.fileobj.accept()
        print(f'REACHABLE {key.data} {addr[0]}', flush=True)
        conn.close()

for s in sockets:
    s.close()
" "$PORTS_COMMA" || true)

  print_summary
fi

#!/usr/bin/env bash
# chk-cve.sh - SOLO LECTURA. Comprueba CVE de PHP, nginx y Apache en el host y en contenedores Docker.
# Uso (root): curl -fsSL https://raw.githubusercontent.com/kopernix/server-utils/<COMMIT>/scripts/chk-cve.sh | sudo bash
# Cubre: PHP (oct+nov 2026)
#        nginx: nginx2root (18/11/2026, fix 1.30.7/1.31.9) + actualización 09/12/2026 (fix 1.30.9/1.31.11)
#        Apache: CVE-2026-119618 (11/11/2026, fix 2.4.71) + 14 CVE de 2.4.72 (09/12/2026, crítico CVE-2026-137827)
# Mitigación PHP: comprueba que session.upload_progress.enabled esté Off (php.ini, conf.d, pools FPM, Apache).
# Listas de CVE a 14/12/2026: contrastar con las advisories oficiales. NO_COLOR=1 desactiva colores.
#
# Author: Joan Puiggali aka kopernix
# License: MIT

PHP_CVES="109618 109619 129496 126714 115560"
# nginx. NOV: críticos (falta = vulnerable). DIC: falta = revisar (la distro puede marcarlos "no afectado").
NGX_NOV="123007 123633 123634 113425"
NGX_DIC="137663 141128 141132 141138 141133"
NGX_H3_NOV="121810"; NGX_H3_DIC="141135"   # solo HTTP/3: nginx >= 1.25.0
# Apache: CVE:versión-mínima-afectada[:versión-que-lo-corrige]. MAIN = crítico/importante (requieren HTTP/2); MINOR = resto de 2.4.72
AP_MAIN="119618:2.4.55:2.4.71 137827:2.4.17 130807:2.4.17"
AP_MINOR="121991:2.4.26 138782:2.4.47 141404:2.4.55 106165:2.4.23 128881:2.4.0 136280:2.4.28 137884:2.4.55 58577:2.4.58 130902:2.4.0 135118:2.4.0 138785:2.4.55 140065:2.4.20"
AP_ALL=$(for x in $AP_MAIN $AP_MINOR; do printf '%s ' "${x%%:*}"; done)
NOK=0 NWARN=0 NBAD=0 CTX=host; ISSUES=()

# ---------- presentación ----------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then R=$'\e[31m' G=$'\e[32m' Y=$'\e[33m' B=$'\e[1m' D=$'\e[2m' N=$'\e[0m'
else R='' G='' Y='' B='' D='' N=''; fi
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in *[Uu][Tt][Ff]*8*) SO='✔' SW='⚠' SX='✖' L='━━━';; *) SO='OK' SW='!!' SX='XX' L='===';; esac
sec(){ printf '\n%s%s %s %s%s\n' "$B" "$L" "$*" "$L" "$N"; }
sub(){ printf ' %s%s%s\n' "$B" "$*" "$N"; }
ok(){ NOK=$((NOK+1)); printf '   %s%s%s %s\n' "$G" "$SO" "$N" "$*"; }
warn(){ NWARN=$((NWARN+1)); ISSUES+=("$Y$SW$N [$CTX] $*"); printf '   %s%s%s %s\n' "$Y" "$SW" "$N" "$*"; }
vuln(){ NBAD=$((NBAD+1)); ISSUES+=("$R$SX [$CTX] $*$N"); printf '   %s%s %s%s\n' "$R" "$SX" "$*" "$N"; }
note(){ printf '     %s· %s%s\n' "$D" "$*" "$N"; }

# ---------- versiones ----------
ge(){ [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]; }   # $1 >= $2
php_ok(){ case ${1%.*} in 8.2) f=8.2.36;; 8.3) f=8.3.37;; 8.4) f=8.4.28;; 8.5) f=8.5.13;; *) ge "$1" 8.6.0; return;; esac; ge "$1" "$f"; }
ngx_nov(){ case ${1%.*} in 1.30) f=1.30.7;; 1.31) f=1.31.9;; *) ge "$1" 1.32.0; return;; esac; ge "$1" "$f"; }
ngx_dic(){ case ${1%.*} in 1.30) f=1.30.9;; 1.31) f=1.31.11;; *) ge "$1" 1.32.0; return;; esac; ge "$1" "$f"; }
# missing <necesarios> <presentes>: imprime los que faltan
missing(){ local c m=""; for c in $1; do [[ " $2 " == *" $c "* ]] || m="$m $c"; done; echo "${m# }"; }
# clfound <cves> : lee changelog por stdin, imprime los CVE encontrados
clfound(){ local t c; t=$(cat); for c in $1; do grep -q "CVE-2026-$c" <<<"$t" && printf '%s ' "$c"; done; }

# nopkgcl <etiqueta> <versión-paquete>: paquete de la distro sin changelog -> no se puede comprobar el backport
nopkgcl(){ warn "$1: paquete de la distro ($2) sin changelog (¿imagen slim?): no se puede comprobar el backport → revisar la versión en el tracker de la distro"; }
# ngx_eval <ver> <cves-en-changelog> <hay-changelog 0/1> [<versión paquete nginx-common>]
ngx_eval(){ local v=$1 cl=$2 has=$3 pkg=${4:-} rn=$NGX_NOV rd=$NGX_DIC mn md
  ge "$v" 1.25.0 && { rn="$rn $NGX_H3_NOV"; rd="$rd $NGX_H3_DIC"; }
  if ngx_dic "$v"; then ok "nginx $v ${D}(≥ 1.30.9/1.31.11)${N}"; return; fi
  ngx_nov "$v" && rn=""   # la versión upstream ya trae los fixes de nov: no exigirlos en el changelog
  if [ "$has" = 1 ]; then mn=$(missing "$rn" "$cl"); md=$(missing "$rd" "$cl")
    if [ -n "$mn" ]; then vuln "nginx $v: faltan fixes de nov (críticos): $mn${md:+ · y de dic: $md}"
    elif [ -n "$md" ]; then warn "nginx $v: nov OK, faltan en changelog los de dic: $md → actualizar o confirmar 'no afectado' en el tracker"
    else ok "nginx $v ${D}(backport: nov + dic en changelog)${N}"; fi
  elif [ -n "$pkg" ]; then nopkgcl "nginx $v" "$pkg"
  elif ngx_nov "$v"; then vuln "nginx $v: tiene el fix de nov, falta el de dic → actualizar a 1.30.9/1.31.11"
  else vuln "nginx $v: sin fixes de nov ni dic → actualizar a 1.30.9/1.31.11"; fi; }

# cl <glob-doc> <cves...>: imprime los CVE que faltan en el changelog. rc 0=todos, 1=faltan, 2=sin changelog
cl(){ local g=$1 c m="" log; shift; log=$(zcat $g/changelog.Debian.gz 2>/dev/null); [ -n "$log" ] || return 2
  for c; do grep -q "CVE-2026-$c" <<<"$log" || m="$m $c"; done; echo "$m"; [ -z "$m" ]; }
verdict(){ local l=$1 g=$2 m; shift 2; m=$(cl "$g" "$@"); case $? in
  0) ok "$l ${D}(backport: CVEs en changelog)${N}";; 2) warn "$l: sin changelog, revisar a mano";; *) vuln "$l: faltan en changelog:$m";; esac; }

# stale <proceso>: corre con binarios/módulos reemplazados -> falta reiniciar
stale(){ local p r=0 ns; ns=$(readlink /proc/1/ns/mnt); for p in $(pgrep "$1"); do
  [ "$(readlink /proc/$p/ns/mnt 2>/dev/null)" = "$ns" ] || continue   # ignorar procesos de contenedores
  if readlink /proc/$p/exe 2>/dev/null | grep -q "(deleted)" || grep -qE '/usr/lib(64)?/(php|apache2|httpd)/.*\(deleted\)' /proc/$p/maps 2>/dev/null; then
    vuln "$1 (pid $p) sigue con binarios/módulos antiguos → reiniciar el servicio"; return; fi; r=1; done
  [ $r = 1 ] && ok "$1 en ejecución con binarios actuales"; }

# Apache: HTTP/2 activo? on = módulo + 'Protocols h2/h2c', mod = módulo sin Protocols h2, off = sin módulo
ap_h2(){ if (apache2ctl -M || httpd -M) 2>/dev/null | grep -qE '^ *http2_module'; then
    grep -rhiE '^[[:space:]]*Protocols[[:space:]].*[[:space:]]h2c?([[:space:]]|$)' /etc/apache2 /etc/httpd /usr/local/apache2/conf 2>/dev/null | grep -q . && echo on || echo mod
  else echo off; fi; }
# ¿reverse DNS de clientes? (condición del crítico CVE-2026-137827 junto con HTTP/2)
ap_hl(){ grep -rhiE '^[[:space:]]*(HostnameLookups[[:space:]]+(on|double)|Require[[:space:]]+(not[[:space:]]+)?host[[:space:]])' \
  /etc/apache2 /etc/httpd /usr/local/apache2/conf 2>/dev/null | grep -q . && echo 1 || echo 0; }
# ap_req <lista CVE:min[:fix]> <ver>: CVE de la lista que aplican a esa versión upstream (>= min y < fix)
ap_req(){ local x c mn fx; for x in $1; do IFS=: read -r c mn fx <<<"$x"; ge "$2" "$mn" || continue
  [ -n "$fx" ] && ge "$2" "$fx" && continue; printf '%s ' "$c"; done; }
# ap_eval <ver> <h2 on/mod/off> <cves-en-changelog> <hay-changelog 0/1> <reverse-dns 0/1> [<versión paquete apache2-bin>]
ap_eval(){ local v=$1 h2=$2 cl=$3 has=$4 hl=$5 pkg=${6:-} mm mi
  if ge "$v" 2.4.72; then ok "Apache $v ${D}(≥ 2.4.72)${N}"; return; fi
  [ "$h2" = on ] && [ "$hl" = 1 ] && note "HTTP/2 + reverse DNS (HostnameLookups/Require host): condición del crítico CVE-2026-137827"
  if [ "$has" = 1 ]; then
    mm=$(missing "$(ap_req "$AP_MAIN" "$v")" "$cl"); mi=$(missing "$(ap_req "$AP_MINOR" "$v")" "$cl")
    # < 2.4.55 queda fuera del rango upstream de 119618, pero la distro puede llevar un mod_http2 más nuevo
    local w=0; if [ "$h2" = on ] && ! ge "$v" 2.4.55 && [[ " $cl " != *" 119618 "* ]]; then w=1
      warn "Apache $v con HTTP/2 activo: CVE-2026-119618 no figura en changelog (fuera del rango upstream; la distro puede llevar un mod_http2 más nuevo) → revisar"; fi
    if [ -z "$mm$mi" ]; then [ $w = 1 ] || ok "Apache $v ${D}(backport: CVE nov + 2.4.72 en changelog)${N}"; return; fi
    if [ -z "$mm" ]; then warn "Apache $v: críticos OK; faltan en changelog (menores de 2.4.72): $mi → actualizar o confirmar 'no afectado'"; return; fi
    case $h2 in
      on)  vuln "Apache $v con HTTP/2 activo: faltan $mm → actualizar a 2.4.72 o desactivar HTTP/2";;
      mod) warn "Apache $v: faltan $mm; mod_http2 cargado sin 'Protocols h2' (hoy no expuesto) → actualizar";;
      *)   warn "Apache $v: faltan $mm (requieren HTTP/2, no activo) → actualizar igualmente";;
    esac
  elif [ -n "$pkg" ]; then nopkgcl "Apache $v" "$pkg"
  else   # build upstream (imagen httpd oficial, compilado...)
    case $h2 in
      on)  vuln "Apache $v con HTTP/2 activo: afectado por CVE-2026-137827/130807$(ge "$v" 2.4.55 && ! ge "$v" 2.4.71 && echo '/119618') → actualizar a 2.4.72";;
      *)   warn "Apache $v < 2.4.72 (14 CVE; los críticos requieren HTTP/2, no activo) → actualizar";;
    esac
  fi; }

# Mitigación PHP: session.upload_progress.enabled debe estar Off (por defecto PHP lo tiene On).
# Fragmento POSIX sh que se ejecuta igual en el host y en los contenedores.
# Imprime una línea "up=<etiqueta>|On|Off|<detalle>" por cada SAPI web de PHP.
read -r -d '' UPC <<'EOS'
upb(){ case $(printf '%s' "$1" | sed 's/;.*//' | tr -d " \"'\t" | tr 'A-Z' 'a-z') in 1|on|true|yes) echo On;; *) echo Off;; esac; }
upi(){ "$@" 2>/dev/null | sed -n 's/^session\.upload_progress\.enabled => \([A-Za-z0-9]*\) =>.*/\1/p' | head -1; }
# upini <defecto> <ficheros ini...>: última directiva que aparezca; si no hay ninguna, el defecto compilado
upini(){ d0=$1; shift; l=$(grep -hiE '^[[:space:]]*session\.upload_progress\.enabled[[:space:]]*=' "$@" 2>/dev/null | tail -1)
  if [ -n "$l" ]; then upb "${l#*=}"; else echo "$d0"; fi; }
# updef <ver>: defecto compilado (las versiones parcheadas lo traen Off); sin binario para preguntar -> On
updef(){ for y in /usr/sbin/php-fpm$1 /usr/bin/php$1 /usr/bin/php-cgi$1; do [ -x "$y" ] || continue
    r=$(upi "$y" -n -i); [ -n "$r" ] && { echo "$r"; return; }; done; echo On; }
upfpm(){ g=$1 lb=$2 np=0 non=0 on=''; shift 2
  for f; do [ -f "$f" ] || continue; np=$((np+1))
    l=$(grep -hiE '^[[:space:]]*php(_admin)?_(value|flag)\[session\.upload_progress\.enabled\][[:space:]]*=' "$f" | tail -1)
    if [ -n "$l" ]; then v=$(upb "${l#*=}"); else v=$g; fi
    [ "$v" = On ] && { non=$((non+1)); on="$on $(basename "$f" .conf)"; }; done
  if [ $np = 0 ]; then echo "up=$lb|$g|php.ini"
  elif [ $non = 0 ]; then echo "up=$lb|Off|$np pools"
  else echo "up=$lb|On|$non/$np pools:$on"; fi; }
upap(){ f=$(grep -rliE '^[[:space:]]*php_(admin_)?(flag|value)[[:space:]]+session\.upload_progress\.enabled[[:space:]]+"?(on|1|true|yes)' \
    /etc/apache2 /etc/httpd /usr/local/apache2/conf 2>/dev/null | head -3 | tr '\n' ' ')
  if [ "$1" = On ]; then echo "up=$2|On|php.ini"; elif [ -n "$f" ]; then echo "up=$2|On|override en Apache: $f"; else echo "up=$2|Off|php.ini"; fi; }
if [ -d /etc/php ]; then   # Debian/Ubuntu (y sury): /etc/php/<ver>/<sapi>
  for d in /etc/php/*/fpm /etc/php/*/apache2 /etc/php/*/cgi; do [ -f "$d/php.ini" ] || continue
    V=${d#/etc/php/}; V=${V%%/*}; s=${d##*/}
    case $s in fpm) x=/usr/sbin/php-fpm$V;; apache2) x=/usr/lib/apache2/modules/libphp$V.so;; *) x=/usr/bin/php-cgi$V;; esac
    [ -e "$x" ] || continue   # config residual de un paquete ya desinstalado
    g=$(upini "$(updef "$V")" "$d/php.ini" "$d"/conf.d/*.ini)
    case $s in fpm) upfpm "$g" "php$V-fpm" "$d"/pool.d/*.conf;; apache2) upap "$g" "php$V apache2";; *) echo "up=php$V-cgi|$g|php.ini";; esac
  done
else   # imágenes oficiales php:*, RHEL...: preguntar al binario
  x=$(command -v php-fpm || command -v php)
  if [ -n "$x" ]; then
    g=$(upi "$x" -i)
    if [ -n "$g" ]; then   # vacío = sin extensión session
      if [ "${x##*/}" = php-fpm ]; then upfpm "$g" php-fpm /usr/local/etc/php-fpm.d/*.conf /etc/php-fpm.d/*.conf
      elif command -v apache2 >/dev/null || command -v httpd >/dev/null; then upap "$g" "php apache"
      else echo "up=php|$g|php.ini"; fi
    fi
  fi
fi
EOS
# up_eval <"etiqueta|On/Off|detalle"...>
up_eval(){ local e l s d; for e; do IFS='|' read -r l s d <<<"$e"
  if [ "$s" = Off ]; then ok "$l: session.upload_progress.enabled=Off ${D}($d)${N}"
  else warn "$l: session.upload_progress.enabled=On ($d) → poner Off (mitigación) y recargar el servicio"; fi; done; }

# dpkgv <patrón>: versión del primer paquete instalado que coincide (vacío si no hay dpkg o no está)
dpkgv(){ dpkg-query -W -f='${Status} ${Version}\n' "$1" 2>/dev/null | sed -n 's/^install ok installed //p' | head -1; }

# ================= HOST =================
[ "$(id -u)" = 0 ] || printf '%s%s Sin root los resultados de procesos y config son incompletos%s\n' "$Y" "$SW" "$N"
sec "HOST · $(hostname) · $(. /etc/os-release 2>/dev/null; echo "$PRETTY_NAME")"
seen=0

if command -v dpkg-query >/dev/null; then
  mapfile -t PKGS < <(dpkg-query -W -f='${Status}|${Package}|${Version}\n' 'libapache2-mod-php*' 'php*-fpm' 'php*-cgi' 2>/dev/null \
    | grep -E '^install ok installed\|(libapache2-mod-php|php)[0-9]')
  if [ ${#PKGS[@]} -gt 0 ]; then sub PHP; seen=1
    for line in "${PKGS[@]}"; do IFS='|' read -r _ p v <<<"$line"; u=${v#*:}; u=${u%%[-+~]*}
      if php_ok "$u"; then ok "$p $v"; else verdict "$p $v" "/usr/share/doc/$p" $PHP_CVES; fi; done
    stale php-fpm
  fi
fi

mapfile -t UPH < <(sh -c "$UPC" 2>/dev/null | sed -n 's/^up=//p')
if [ ${#UPH[@]} -gt 0 ]; then sub "PHP · mitigación session.upload_progress"; seen=1; up_eval "${UPH[@]}"; fi

if command -v nginx >/dev/null; then sub nginx; seen=1
  v=$(nginx -v 2>&1 | sed -n 's|.*nginx/\([0-9.]*\).*|\1|p')
  log=$(zcat /usr/share/doc/nginx*/changelog.Debian.gz 2>/dev/null; rpm -q --changelog nginx 2>/dev/null)
  ngx_eval "$v" "$(clfound "$NGX_NOV $NGX_DIC $NGX_H3_NOV $NGX_H3_DIC" <<<"$log")" "$([ -n "$log" ] && echo 1 || echo 0)" "$(dpkgv nginx-common)"
  cfg=$(nginx -T 2>/dev/null | sed 's/#.*//'); exp=""   # sin comentarios
  # etiqueta=regex (directivas; 'mp4;' solo como directiva, no la línea de mime.types)
  kw=('http2=\bhttp2\b' 'mail=\bmail *\{' 'mirror=\bmirror\b' 'ssi=\bssi +on\b' 'proxy_pass+variable=\bproxy_pass[^;]*\$'
      'auth_request=\bauth_request\b' 'mp4=(^|[{;])[[:space:]]*mp4[[:space:]]*;' 'underscores_in_headers=\bunderscores_in_headers +on\b'
      '$document_root-al-cliente=\b(add_header|return)[^;]*\$document_root' 'root/alias+variable=\b(root|alias) +[^;]*\$')
  ge "$v" 1.25.0 && kw+=('quic=\bquic\b')
  for k in "${kw[@]}"; do
    n=$(grep -Eic "${k#*=}" <<<"$cfg"); [ "$n" -gt 0 ] && exp="$exp ${k%%=*}($n)"; done
  [ -n "$exp" ] && note "config con funciones afectadas:$exp"
  stale nginx
fi

APB=$(command -v apache2 || command -v httpd)
if [ -n "$APB" ]; then sub Apache; seen=1
  v=$("$APB" -v 2>/dev/null | sed -n 's|.*Apache/\([0-9.]*\).*|\1|p')
  log=$(zcat /usr/share/doc/apache2*/changelog.Debian.gz 2>/dev/null; rpm -q --changelog httpd 2>/dev/null)
  ap_eval "$v" "$(ap_h2)" "$(clfound "$AP_ALL" <<<"$log")" "$([ -n "$log" ] && echo 1 || echo 0)" "$(ap_hl)" "$(dpkgv apache2-bin)"
  stale "$(basename "$APB")"
fi
[ $seen = 0 ] && note "sin PHP/nginx/Apache en el host"

# ================= DOCKER =================
if command -v docker >/dev/null && docker info >/dev/null 2>&1; then
  sec DOCKER; n=0
  for c in $(docker ps --format '{{.Names}}'); do CTX=$c; n=$((n+1))
    out=$(docker exec -i -e PC="$PHP_CVES" -e NC="$NGX_NOV $NGX_DIC $NGX_H3_NOV $NGX_H3_DIC" -e AC="$AP_ALL" -e UPC="$UPC" "$c" sh -s 2>/dev/null <<'EOS'
has(){ for c in $2; do zcat $1 2>/dev/null | grep -q "CVE-2026-$c" || return 1; done; }
pkgv(){ dpkg-query -W -f='${Status} ${Version}\n' "$1" 2>/dev/null | sed -n 's/^install ok installed //p' | head -1; }
v=$(php -r 'echo PHP_VERSION;' 2>/dev/null)
[ -z "$v" ] && for b in php-fpm php-fpm8.5 php-fpm8.4 php-fpm8.3 php-fpm8.2 php-fpm8.1 php-fpm7.4 php-fpm7.3; do
  v=$($b -v 2>/dev/null | sed -n '1s/^PHP \([0-9][0-9.]*\).*/\1/p'); [ -n "$v" ] && break; done
[ -n "$v" ] && echo "php=$v" && echo "phppkg=$(pkgv 'php*-common')" && has '/usr/share/doc/php*/changelog.Debian.gz' "$PC" && echo phpfix=1
v=$(nginx -v 2>&1 | sed -n 's|.*nginx/\([0-9][0-9.]*\).*|\1|p')
cf(){ t=$(cat); [ -n "$t" ] && echo "$2has=1"; echo "$2cl=$(for c in $1; do printf '%s\n' "$t" | grep -q "CVE-2026-$c" && printf '%s ' "$c"; done)"; }
[ -n "$v" ] && echo "nginx=$v" && echo "ngxpkg=$(pkgv nginx-common)" && { zcat /usr/share/doc/nginx*/changelog.Debian.gz 2>/dev/null; rpm -q --changelog nginx 2>/dev/null; } | cf "$NC" ngx
v=$( (openresty -v || nginx -v) 2>&1 | sed -n 's|.*openresty/\([0-9][0-9.]*\).*|\1|p' | head -1); [ -n "$v" ] && echo "openresty=$v"
v=$( (apache2 -v || httpd -v) 2>/dev/null | sed -n 's|.*Apache/\([0-9.]*\).*|\1|p' | head -1)
if [ -n "$v" ]; then echo "apache=$v"; echo "appkg=$(pkgv apache2-bin)"
  if (apache2ctl -M || httpd -M) 2>/dev/null | grep -qE '^ *http2_module'; then
    grep -rhiE '^[[:space:]]*Protocols[[:space:]].*[[:space:]]h2c?([[:space:]]|$)' /etc/apache2 /etc/httpd /usr/local/apache2/conf 2>/dev/null | grep -q . && echo aph2=on || echo aph2=mod
  else echo aph2=off; fi
  { zcat /usr/share/doc/apache2*/changelog.Debian.gz 2>/dev/null; rpm -q --changelog httpd 2>/dev/null; } | cf "$AC" ap
  grep -rhiE '^[[:space:]]*(HostnameLookups[[:space:]]+(on|double)|Require[[:space:]]+(not[[:space:]]+)?host[[:space:]])' /etc/apache2 /etc/httpd /usr/local/apache2/conf 2>/dev/null | grep -q . && echo aphl=1
fi
eval "$UPC"
exit 0
EOS
) || { sub "$c"; warn "sin shell/exec: revisar la imagen a mano"; continue; }
    php='' phpfix='' phppkg='' nginx='' ngxcl='' ngxhas=0 ngxpkg='' openresty='' apache='' aph2='' apcl='' aphas=0 aphl=0 appkg='' UPS=()
    while IFS='=' read -r k v; do case $k in php|phpfix|phppkg|nginx|ngxcl|ngxhas|ngxpkg|openresty|apache|aph2|apcl|aphas|aphl|appkg) printf -v "$k" '%s' "$v";; up) UPS+=("$v");; esac; done <<<"$out"
    sub "$c"
    if [ -z "$php$nginx$openresty$apache" ]; then note "sin PHP/nginx/Apache"; continue; fi
    if [ -n "$php" ]; then
      if php_ok "$php"; then ok "PHP $php"; elif [ "$phpfix" = 1 ]; then ok "PHP $php ${D}(backport de la distro)${N}"
      elif [ -n "$phppkg" ]; then nopkgcl "PHP $php" "$phppkg"
      else vuln "PHP $php → recrear con imagen 8.2.36/8.3.37/8.4.28/8.5.13 o superior"; fi; fi
    [ ${#UPS[@]} -gt 0 ] && up_eval "${UPS[@]}"
    [ -n "$nginx" ] && ngx_eval "$nginx" "$ngxcl" "$ngxhas" "$ngxpkg"
    [ -n "$openresty" ] && warn "OpenResty $openresty (lleva nginx): comprobar si incluye los fixes del 18/11 y del 09/12"
    [ -n "$apache" ] && ap_eval "$apache" "$aph2" "$apcl" "$aphas" "$aphl" "$appkg"
  done
  [ $n = 0 ] && note "no hay contenedores en ejecución"
  CTX=host
fi

# ================= RESUMEN =================
sec RESUMEN
printf '   %s%s %d OK%s    %s%s %d revisar%s    %s%s %d vulnerable%s\n' "$G" "$SO" "$NOK" "$N" "$Y" "$SW" "$NWARN" "$N" "$R" "$SX" "$NBAD" "$N"
for i in "${ISSUES[@]}"; do printf '   %s\n' "$i"; done
[ $((NBAD+NWARN)) = 0 ] && printf '   %sTodo correcto%s\n' "$G" "$N"
echo
[ "$NBAD" -eq 0 ]


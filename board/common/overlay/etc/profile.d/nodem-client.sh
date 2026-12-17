# nodem-client falls back to a conf dir path compiled into the binary (the build
# machine's source tree); point login shells at the real one, as S15nodem-client does.
[ -r /etc/default/nodem-client ] && . /etc/default/nodem-client
export NODEM_CLIENT_CONF="${NODEM_CLIENT_CONF:-/data/nodem}"
[ -n "$SDL_VIDEODRIVER" ] && export SDL_VIDEODRIVER

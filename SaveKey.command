#!/bin/zsh
set -eu
cd "${0:A:h}"
umask 077
exec /usr/bin/python3 -I - <<'PY'
import os, stat, sys, termios, re, resource
resource.setrlimit(resource.RLIMIT_CORE, (0,0))
path='.env.local'
if os.path.lexists(path):
    sys.exit('已有本地配置，未写入。')
try:
    with open('/dev/tty','r+b',buffering=0) as tty:
        state=termios.tcgetattr(tty)
        hidden=termios.tcgetattr(tty)
        hidden[3] &= ~(termios.ECHO | termios.ECHONL)
        termios.tcsetattr(tty,termios.TCSAFLUSH,hidden)
        try:
            tty.write('AppleNewsCN 仅本机保存，输入不会显示。API key 然后回车：'.encode())
            value=tty.readline(512).strip()
        finally:
            termios.tcsetattr(tty,termios.TCSAFLUSH,state)
            tty.write(b'\n')
    if not re.fullmatch(rb'sk-[a-zA-Z0-9_-]{30,490}',value):
        sys.exit('格式不符，未写入。')
    fd=os.open(path,os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW,0o600)
    with os.fdopen(fd,'wb') as f:
        info=os.fstat(fd)
        if info.st_uid!=os.getuid() or stat.S_IMODE(info.st_mode)!=0o600:
            sys.exit('权限异常，未写入。')
        f.write(b'OPENAI_API_KEY='+value+b'\n')
    print('已保存到 .env.local，仅当前用户可读写。')
except (OSError, KeyboardInterrupt, termios.error):
    sys.exit('未能完成保存。')
PY

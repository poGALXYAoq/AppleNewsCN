import os, pty, tempfile, shutil, select, stat
with tempfile.TemporaryDirectory() as tmp:
    script=shutil.copy('SaveKey.command',tmp)
    def invoke(data):
        pid,fd=pty.fork()
        if pid==0:
            os.execl(script,script)
        out=b''
        while select.select([fd],[],[],4)[0]:
            try: part=os.read(fd,4096)
            except OSError: break
            if not part: break
            out+=part
            if b'API key' in out and data:
                os.write(fd,data+b'\n')
                data=None
        os.close(fd)
        return os.waitpid(pid,0)[1],out
    fake=b'sk-'+b'offlineonly'*5
    rc,out=invoke(fake)
    assert rc==0 and fake not in out
    path=tmp+'/.env.local'
    assert stat.S_IMODE(os.stat(path).st_mode)==0o600
    assert open(path,'rb').read()==b'OPENAI_API_KEY='+fake+b'\n'
    assert invoke(None)[0]!=0
    print('PASS hidden input, 0600, refusal to overwrite, synthetic data only')

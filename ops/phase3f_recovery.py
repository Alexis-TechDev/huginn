"""Protected, read-only source backups and separate-volume Phase 3F restore.
Windows only; never prints dump bytes, application keys or database passwords.
"""
import ctypes, hashlib, json, os, secrets, subprocess, time
from pathlib import Path
D = ["docker", "--context", "desktop-linux"]
ROOT = Path(__file__).resolve().parents[1]
DEST = Path(os.environ["LOCALAPPDATA"]) / "DFS-Recovery"
CONTAINER = "dfs3f-rehearsal-20261202"
VOLUME = CONTAINER + "-data"
class Blob(ctypes.Structure):
    _fields_ = [("size",ctypes.c_ulong),("data",ctypes.POINTER(ctypes.c_ubyte))]
def crypt(data, decrypt=False):
    buf = ctypes.create_string_buffer(data)
    source = Blob(len(data),ctypes.cast(buf,ctypes.POINTER(ctypes.c_ubyte)))
    target = Blob()
    api = ctypes.windll.crypt32.CryptUnprotectData if decrypt else ctypes.windll.crypt32.CryptProtectData
    ok = api(ctypes.byref(source),None,None,None,None,1,ctypes.byref(target))
    if not ok: raise ctypes.WinError()
    try: return ctypes.string_at(target.data,target.size)
    finally: ctypes.windll.kernel32.LocalFree(target.data)
def run(args, data=None, env=None):
    p = subprocess.run([*D,*args],input=data,stdout=subprocess.PIPE,stderr=subprocess.PIPE,env=env)
    if p.returncode: raise RuntimeError("Docker operation failed (output withheld to protect secrets): " + args[0])
    return p.stdout
def protect(name, data):
    path = DEST / name
    encrypted = crypt(data)
    with path.open("xb") as f: f.write(encrypted)
    assert crypt(path.read_bytes(),True) == data
    return {"file":str(path),"bytes":len(encrypted),"sha256":hashlib.sha256(data).hexdigest(),"encrypted_sha256":hashlib.sha256(encrypted).hexdigest()}
def sql(container, database, text):
    return run(["exec",container,"psql","-X","-v","ON_ERROR_STOP=1","-U","huginn","-d",database,"-Atc",text]).decode().strip()
def inventory(container,database):
    tables=sql(container,database,"SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename").splitlines()
    result={}
    for table in tables:
        assert table.replace("_","").isalnum()
        q='"'+table+'"'
        result[table]=sql(container,database,"SELECT count(*)::text || ':' || md5(coalesce(string_agg(h,',' ORDER BY h),'')) FROM (SELECT md5(row_to_json(t)::text) h FROM "+q+" t) rows")
    return result
def main():
    DEST.mkdir(exist_ok=True)
    existing=run(["ps","-a","--format","{{.Names}}"]).decode().splitlines()
    if CONTAINER in existing: raise RuntimeError("Rehearsal already exists; do not overwrite")
    stamp=time.strftime("%Y%m%d-%H%M%S")
    source_image=run(["inspect","--format","{{.Image}}","dfs1b-restore"]).decode().strip()
    if not source_image.startswith("sha256:"): raise RuntimeError("Expected immutable source image ID")
    manifest={"source_image":source_image,"source_container":"dfs1b-restore","postgres":sql("dfs1b-restore","postgres","SELECT version()"),"backups":{}}
    archives={}
    for db in ("dfs1b_browser","huginn","dfs1b_checks"):
        before=inventory("dfs1b-restore",db)
        dump=run(["exec","dfs1b-restore","pg_dump","-U","huginn","-d",db,"-Fc","--no-password"])
        assert dump.startswith(b"PGDMP")
        after=inventory("dfs1b-restore",db)
        if before != after: raise RuntimeError("Source changed during backup; repeat under approved quiescence")
        archives[db]=dump
        manifest["backups"][db]={**protect("phase3f-"+stamp+"-"+db+".dump.dpapi",dump),"inventory":before}
    # The running browser's process environment is captured into DPAPI only.
    ruby='Dir["/proc/[0-9]*/environ"].each { |p| begin; v=File.binread(p).split("\\0").find { |x| x.start_with?("APP_SECRET_TOKEN=") }; if v; print v.split("=",2).last; exit; end; rescue Errno::EACCES,Errno::ENOENT; end }; exit 1'
    browser_key=run(["exec","dfs1b-browser","ruby","-e",ruby])
    manifest["browser_key"]=protect("phase3f-"+stamp+"-browser-key.dpapi",browser_key)
    run(["start","dfs1b-checks"])
    check_key=run(["exec","dfs1b-checks","cat","/tmp/test-secret"]).strip()
    manifest["checks_key"]=protect("phase3f-"+stamp+"-checks-key.dpapi",check_key)
    password=secrets.token_hex(32)
    manifest["rehearsal_password"]=protect("phase3f-"+stamp+"-rehearsal-password.dpapi",password.encode())
    env=dict(os.environ,POSTGRES_PASSWORD=password)
    run(["volume","create",VOLUME])
    run(["run","-d","--name",CONTAINER,"--network","dfs1b-private","--restart","no","--env","POSTGRES_USER=huginn","--env","POSTGRES_PASSWORD","--mount","type=volume,src="+VOLUME+",dst=/var/lib/postgresql",source_image],env=env)
    for attempt in range(30):
        p=subprocess.run([*D,"exec",CONTAINER,"pg_isready","-U","huginn"],capture_output=True)
        if p.returncode==0: break
        time.sleep(1)
    else: raise RuntimeError("Target did not become ready")
    for db,dump in archives.items():
        target="rehearsal_"+db
        sql(CONTAINER,"postgres",'CREATE DATABASE "'+target+'" OWNER huginn')
        run(["exec","-i",CONTAINER,"pg_restore","--exit-on-error","--single-transaction","--no-owner","-U","huginn","-d",target],data=dump)
        restored=inventory(CONTAINER,target)
        assert restored == manifest["backups"][db]["inventory"]
        manifest["backups"][db]["restored_database"]=target
        manifest["backups"][db]["restore_exact_match"]=True
        print("PASS encrypted backup and exact table reconciliation:",db,len(restored),"tables",flush=True)
    manifest["container"]=CONTAINER
    manifest["volume"]=VOLUME
    target=DEST / ("phase3f-"+stamp+"-manifest.json")
    target.write_text(json.dumps(manifest,indent=2))
    print("Manifest:",target)
if __name__=="__main__": main()

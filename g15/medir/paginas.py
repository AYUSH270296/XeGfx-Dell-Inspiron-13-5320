# Conta as paginas que a UHD recebeu enquanto um comando roda (debug.xegfx_pages e xegfx_eb), e se a reserva secou. Sem senha.
#   python3 -I g15/medir/paginas.py out/memoria-nova 3 3840 2160 6 300
import subprocess,re,sys,time
def le():
    p=subprocess.run(['sysctl','-n','debug.xegfx_pages'],capture_output=True,text=True).stdout; d={}
    m=re.search(r'clean_pages (\d+) dirty_pages (\d+)',p); d['livres']=int(m[1]); d['sujas']=int(m[2])
    for n,c,u,pg,s,x in re.findall(r'(\w+) calls (\d+) us (\d+) pages (\d+) slow (\d+) max (\d+)',p): d[n]=(int(c),int(u),int(pg),int(s))
    e=subprocess.run(['sysctl','-n','debug.xegfx_eb'],capture_output=True,text=True).stdout
    for n in ('v_pages','reloc'): m=re.search(n+r' us (\d+) max (\d+) slow (\d+)',e); d['eb_'+n]=(int(m[1]),int(m[3]))
    return d
a=le(); p=subprocess.Popen(sys.argv[1:],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); minl=a['livres']; seco=0; n=0; ant=a; t=[]
while p.poll() is None:
    time.sleep(.03); d=le(); n+=1; minl=min(minl,d['livres']); seco+=d['livres']<512
    dv=d['vp_shmem'][3]-ant['vp_shmem'][3]; ds=d['page_single'][0]-ant['page_single'][0]
    if dv: t.append((d['livres'],ant['livres'],dv,ds,(d['vp_shmem'][1]-ant['vp_shmem'][1])/1000,d['vp_shmem'][2]-ant['vp_shmem'][2]))
    ant=d
b=le()
for k in ('vp_shmem','pool_take','pool_new','pool_zero','page_single','obj_alloc','chunk_direct'):
    c=[y-x for x,y in zip(a[k],b[k])]; print(k.ljust(13),'chamadas %6d  %8.1f ms  %8d paginas  lentas %d'%(c[0],c[1]/1000,c[2],c[3]),' %.2f us/pagina'%(c[1]/c[2]) if c[2] else '')
print('v_pages %.1f ms, lentas %d | reloc %.1f ms, lentas %d'%tuple(z for k in ('eb_v_pages','eb_reloc') for z in ((b[k][0]-a[k][0])/1000,b[k][1]-a[k][1])))
print('reserva: inicio %d, menor %d de 16384 paginas; vazia em %d de %d leituras'%(a['livres'],minl,seco,n))
for x in t[:14]: print('  lenta: livres %d (antes %d), %d lentas, %d avulsas, %.1f ms em %d paginas'%x)

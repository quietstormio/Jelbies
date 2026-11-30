import subprocess,struct,wave,math,sys,glob
EL="el/"
F={k:glob.glob(EL+"*"+v+".mp3")[0] for k,v in dict(shim="004136",pops="004138",boing="004140",stomp="004143",pop="004145",whistle="004148",chime="004150").items()}
G=float(sys.argv[1]) if len(sys.argv)>1 else 0.0   # master gain dB
# name: (file, align_time, align_to ('start'|'peak'), keep_seconds (trim), fade_out_s, target_peak_dBFS)
def peak_pos(f,keep):
    subprocess.run(["ffmpeg","-v","error","-y","-i",f,"-ac","1","-ar","44100","-t",str(keep),"/tmp/_y.wav"],check=True)
    w=wave.open("/tmp/_y.wav");N=w.getnframes();d=struct.unpack("<%dh"%N,w.readframes(N))
    m=max(abs(x) for x in d); return m, max(range(N),key=lambda i:abs(d[i]))/44100
P=[ # key, event time, mode, keep, fade, target dBFS
 ("shim",0.18,"start",1.48,0.4,-14),
 ("pops",1.13,"start",0.52,0.05,-11),
 ("boing",1.65,"peak",0.8,0.15,-7),
 ("stomp",3.92,"peak",0.68,0.1,-2.2),
 ("pop",4.53,"peak",1.2,0.3,-2.2),
 ("whistle",5.22,"start",1.0,0.3,-9),
 ("chime",5.85,"start",2.0,0.0,-12),
]
ins=[];fc=[];lab=[];report=[]
for i,(k,t,mode,keep,fade,tgt) in enumerate(P):
    m,pp=peak_pos(F[k],keep); db=tgt-20*math.log10(m/32768)+G
    off = t-(pp if mode=="peak" else 0)
    if k=="chime": keep=6.5-off; fade=0.5   # trimmed by the end of the clip, faded
    ms=int(round(off*1000))
    chain=f"[{i}:a]atrim=0:{keep:.3f},asetpts=PTS-STARTPTS,afade=t=out:st={keep-fade:.3f}:d={fade:.3f},volume={db:.2f}dB,adelay={ms}:all=1[a{i}]" if fade>0 else f"[{i}:a]atrim=0:{keep:.3f},asetpts=PTS-STARTPTS,volume={db:.2f}dB,adelay={ms}:all=1[a{i}]"
    fc.append(chain); lab.append(f"[a{i}]"); ins+=["-i",F[k]]
    report.append((k,t,mode,round(pp,3),round(off,3),round(db,1),round(keep,2)))
fc.append("".join(lab)+f"amix=inputs={len(P)}:normalize=0:duration=longest,apad=whole_dur=6.5,atrim=0:6.5,afade=t=out:st=6.2:d=0.3,alimiter=limit=0.79:level=0:attack=2:release=50:asc=0[o]")
subprocess.run(["ffmpeg","-v","error","-y"]+ins+["-filter_complex",";".join(fc),"-map","[o]","-ar","44100","-ac","2","mix.wav"],check=True)
for r in report: print(r)

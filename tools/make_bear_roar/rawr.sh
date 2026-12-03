#!/bin/sh
# The bears' rawr (SFX.emoteRoar): Teddy's (jelly4) and Panda's (jelly6) own happy chirps, pitched down and layered with a little tremolo. No new voice.
# Run from the repo root: sh tools/make_bear_roar/rawr.sh
R=BobV1/Audio/Resources
ffmpeg -hide_banner -loglevel error -y -i $R/chirp_jelly4_happy.m4a -i $R/chirp_jelly6_happy.m4a -filter_complex "[0]asetrate=44100*0.82,aresample=44100,tremolo=f=24:d=0.30,volume=1.0[a];[1]asetrate=44100*0.66,aresample=44100,adelay=110,tremolo=f=30:d=0.25,volume=0.75[b];[a][b]amix=inputs=2:normalize=0,lowpass=f=5200,afade=t=out:st=0.55:d=0.2,volume=0.5,alimiter=limit=0.7" -ar 44100 -ac 1 -c:a aac -b:a 96k $R/emote_roar_1.m4a

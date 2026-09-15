@echo off

nasm.exe -g -f win64 -o x64f.obj x64f.s
link.exe /debug /subsystem:windows /entry:"x64f" /nologo /out:x64f.exe x64f.obj kernel32.lib

# escape=`
FROM mcr.microsoft.com/windows/servercore@sha256:76cf422c98ca437b308374d0498280541fa42ac7061bb44015a6c8b70cf4db6a

SHELL ["powershell", "-NoProfile", "-Command", "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue';"]
RUN [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; `
    Invoke-WebRequest -UseBasicParsing https://packages.chef.io/files/stable/habitat/1.6.1245/hab-x86_64-windows.zip -OutFile C:\hab.zip; `
    if ((Get-FileHash C:\hab.zip -Algorithm SHA256).Hash -ne 'cd3a3a068bf356c7997d03fb878a44c3550182d3ea09a4d057864fda43eb2d59') { throw 'Habitat checksum mismatch' }; `
    Expand-Archive C:\hab.zip C:\habitat; `
    Remove-Item C:\hab.zip

COPY . C:\input
ENTRYPOINT ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "C:\\input\\container-verify.ps1"]

@echo off
rem Startet das Promptlabor als eigenes Fenster (Microsoft Edge im App-Modus, ohne Adressleiste).
rem Online-Fassung, damit immer die aktuelle Version startet. Ohne Internet: index.html doppelklicken.
start "" msedge --app="https://lehrerinfrauberg.github.io/Promptlabor/" --start-maximized
if errorlevel 1 start "" "%~dp0index.html"

@echo off
cd /d "%~dp0"
if not exist "core\target\release\nso-qltk.exe" (
  echo Dang bien dich Rust Core...
  pushd core
  cargo build --release
  popd
)
start "" http://127.0.0.1:8787
"core\target\release\nso-qltk.exe"

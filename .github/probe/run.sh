#!/bin/bash
# Temporary: run.sh NAME SECONDS SCRIPT. Nothing started here can hold the step open.
mkdir -p "out/$1"
export RUST_BACKTRACE=1 GPUI_NATIVE="$(cygpath -m "$(ls "$PWD"/native/*/4.0/gpui_native.so native/4.0/gpui_native.so 2>/dev/null | head -1)")"
powershell -ExecutionPolicy Bypass -File .github/probe/shots.ps1 "out/$1" "$2" > "out/$1/shots.log" 2>&1 < /dev/null & shots=$!
ruby -Ilib "${@:3}" > "out/$1/log.txt" 2>&1 < /dev/null & pid=$!
for _ in $(seq "$2"); do kill -0 $pid 2>/dev/null || break; sleep 1; done
if kill -0 $pid 2>/dev/null; then
  echo "HUNG after $2 s"; tasklist | grep -iE "ruby|msedgewebview2" ; kill -9 $pid; code=1
else wait $pid; code=$?; fi
kill -9 $shots 2>/dev/null
echo "exit $code"; grep -v "^request" "out/$1/log.txt" | cut -c1-3500 | tail -200
exit $code

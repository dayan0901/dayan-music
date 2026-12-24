#!/bin/bash
# Starts the check on a simulated iPhone and collects its report and pictures.
mkdir -p check
(cd tool/iphone && python3 range_server.py 9000 > /dev/null 2>&1 &)
phone=$(xcrun simctl list devices available | grep -E "iPhone 1[5-9]" | head -1 | grep -oE "[0-9A-F-]{36}")
xcrun simctl list devices available > check/phones.txt
xcrun simctl boot "$phone" && xcrun simctl bootstatus "$phone" -b > /dev/null
xcrun simctl install "$phone" build/ios/iphonesimulator/Runner.app
xcrun simctl privacy "$phone" grant microphone app.lehar.music
xcrun simctl launch "$phone" app.lehar.music
folder=$(xcrun simctl get_app_container "$phone" app.lehar.music data)/Documents
for _ in $(seq 1200); do
  if [ -s "$folder/picture" ]; then
    name=$(cat "$folder/picture")
    xcrun simctl io "$phone" screenshot --type=jpeg "check/$name.jpg" > /dev/null 2>&1
    rm "$folder/picture"
  fi
  grep -q FINISHED "$folder/report.txt" 2> /dev/null && break
  sleep 0.4
done
xcrun simctl io "$phone" screenshot --type=jpeg check/last.jpg > /dev/null 2>&1
xcrun simctl spawn "$phone" log show --last 10m --predicate 'process == "Runner"' --style compact 2> /dev/null | grep -iE "flutter|error|fault" | tail -400 > check/log.txt
cp "$folder/report.txt" check/ && cat check/report.txt && grep -q FINISHED check/report.txt

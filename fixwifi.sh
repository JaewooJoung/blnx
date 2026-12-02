#!/bin/bash
nmcli dev wifi list --rescan yes
sudo iw dev wlp1s0 scan | grep -E 'SSID|signal' | head -20
nmcli dev wifi connect "와이파이이름" password "비밀번호"
sudo journalctl -u NetworkManager -b --no-pager | tail -30

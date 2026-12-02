#!/bin/bash
sudo dmesg | grep 'firmware ver' | tail -1
journalctl -u NetworkManager --since "10 min ago" --no-pager | grep -iE 'dhcp|ip4|timeout|fail|state' | tail -20


nmcli connection modify JJgal26u connection.autoconnect no      # 핫스팟으로 자동 복귀 막기
sudo modprobe -r ath10k_pci ath10k_core
sudo modprobe ath10k_core cryptmode=1
sudo modprobe ath10k_pci
sleep 5
nmcli connection modify "#Telia-5925E8" ipv4.dhcp-timeout 90 802-11-wireless.cloned-mac-address permanent
nmcli connection up "#Telia-5925E8"

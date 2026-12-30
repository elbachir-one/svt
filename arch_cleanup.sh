#!/usr/bin/env bash

## ==== ArchMate - Cleanup ==== ##

set -uo pipefail

LOG_DIR="${HOME}/.local/share/archmate/logs"
mkdir -p "$LOG_DIR"
CLEANUP_LOG="$LOG_DIR/cleanup.log"

GREEN='\033[1;32m'
BLUE='\033[1;34m'
YELLOW='\033[1;33m'
WHITE='\033[1;37m'
RESET='\033[0m'

get_free_space() {
	df --output=avail / | awk 'NR==2 {print $1}'
}

format_space() {
	local kib="$1"

	if (( kib < 0 )); then
		printf -- "-%s" "$(format_space "$((-kib))")"
	elif (( kib >= 1048576 )); then
		awk -v v="$kib" 'BEGIN {printf "%.2f GB", v/1048576}'
	elif (( kib >= 1024 )); then
		awk -v v="$kib" 'BEGIN {printf "%.2f MB", v/1024}'
	else
		printf "%d KiB" "$kib"
	fi
}

progress_bar() {
	local current="$1"
	local total="$2"
	local width=30
	local percent=0

	(( total > 0 )) && percent=$((current * 100 / total))

	local filled=$((percent * width / 100))
	local empty=$((width - filled))

	printf "\r["
	(( filled > 0 )) && printf "%${filled}s" "" | tr ' ' '▓'
	(( empty > 0 )) && printf "%${empty}s" "" | tr ' ' '▒'
	printf "] %3d%%" "$percent"
}

cleanup_system() {
	local start before after recovered end
	start=$(date +%s)

	echo
	echo -e "${WHITE}╭──────────────────────────────────────────────╮${RESET}"
	echo -e "${WHITE}│                 SYSTEM CLEANUP               │${RESET}"
	echo -e "${WHITE}╰──────────────────────────────────────────────╯${RESET}"
	echo

	before=$(get_free_space)
	echo "Disk space before:  $(format_space "$before") free"
	echo

	echo -e "${BLUE}Cleaning temporary files...${RESET}"
	if sudo systemd-tmpfiles --clean 2>&1 |
		tee -a "$CLEANUP_LOG" >/dev/null; then
		echo -e "${GREEN}✓ Temporary files cleaned${RESET}"
	else
		echo -e "${YELLOW}⚠ Failed to clean some temporary files.${RESET}"
	fi

	echo
	echo -e "${BLUE}Cleaning AUR helper cache...${RESET}"

	local aur_helper=""

	if command -v yay >/dev/null 2>&1; then
		aur_helper="yay"
	elif command -v paru >/dev/null 2>&1; then
		aur_helper="paru"
	fi

	if [[ -n "$aur_helper" ]]; then
		if "$aur_helper" -Sc --noconfirm 2>&1 |
			tee -a "$CLEANUP_LOG" >/dev/null; then
			echo -e "${GREEN}✓ $aur_helper cache cleaned${RESET}"
		else
			echo -e "${YELLOW}⚠ Failed to clean $aur_helper cache.${RESET}"
		fi

		echo
		echo -e "${BLUE}Cleaning old pacman packages...${RESET}"
		if sudo paccache -rk1 2>&1 |
			tee -a "$CLEANUP_LOG" >/dev/null; then
			echo -e "${GREEN}✓ Pacman cache cleaned${RESET}"
		else
			echo -e "${YELLOW}⚠ Failed to clean pacman cache.${RESET}"
		fi
	else
		echo -e "${YELLOW}Neither yay nor paru is installed; skipping AUR cleanup.${RESET}"
	fi

	echo
	echo -e "${BLUE}Cleaning user cache...${RESET}"
	if [[ -d "$HOME/.cache" ]]; then
		find "$HOME/.cache" \
			-mindepth 1 \
			-maxdepth 1 \
			-not -name "chromium" \
			-exec rm -rf -- {} + 2>/dev/null || true
	fi
	echo -e "${GREEN}✓ User cache cleaned${RESET}"

	echo
echo -e "${BLUE}Checking orphaned packages...${RESET}"

local orphans
orphans=$(pacman -Qtdq 2>/dev/null || true)

if [[ -n "$orphans" ]]; then
	local count
	count=$(printf '%s\n' "$orphans" | wc -l)

	echo "Found $count orphaned package(s):"
	echo
	printf '%s\n' "$orphans"
	echo

	read -r -p "Remove these packages? [y/n]: " answer

	if [[ "$answer" =~ ^[Yy]([Ee][Ss])?$ ]]; then
		if printf '%s\n' "$orphans" |
			xargs -r sudo pacman -Rns --noconfirm 2>&1 |
			tee -a "$CLEANUP_LOG" >/dev/null; then
			echo -e "${GREEN}✓ Orphaned packages removed${RESET}"
		else
			echo -e "${YELLOW}⚠ Failed to remove some orphaned packages.${RESET}"
		fi
	else
		echo "Orphan removal skipped."
	fi
else
	echo -e "${GREEN}✓ No orphaned packages found${RESET}"
fi

	echo
	echo -e "${BLUE}Cleaning old journal logs...${RESET}"
	if sudo journalctl --vacuum-time=14d 2>&1 |
		tee -a "$CLEANUP_LOG" >/dev/null; then
		echo -e "${GREEN}✓ Journal logs cleaned${RESET}"
	else
		echo -e "${YELLOW}⚠ Failed to clean journal logs.${RESET}"
	fi

	if command -v flatpak >/dev/null 2>&1; then
		echo
		echo -e "${BLUE}Cleaning unused Flatpak runtimes...${RESET}"
		if flatpak uninstall --unused -y 2>&1 |
			tee -a "$CLEANUP_LOG" >/dev/null; then
			echo -e "${GREEN}✓ Flatpak cleanup complete${RESET}"
		else
			echo -e "${YELLOW}⚠ Failed to clean unused Flatpak runtimes.${RESET}"
		fi
	fi

	after=$(get_free_space)
	recovered=$((after - before))
	end=$(date +%s)

	echo
	echo "────────────────────────────────────────────────"
	echo "Disk space after:   $(format_space "$after") free"

	if (( recovered > 0 )); then
		echo "Recovered:          $(format_space "$recovered")"
	else
		echo "Recovered:          0 KiB"
	fi

	printf "Cleanup runtime:    %02d:%02d\n" \
		$(((end - start) / 60)) \
		$(((end - start) % 60))

	echo
	echo -e "${GREEN}✓ Cleanup completed${RESET}"
	echo "Log: $CLEANUP_LOG"
	echo "────────────────────────────────────────────────"
}

cleanup_system

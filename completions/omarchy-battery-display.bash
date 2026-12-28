# Bash completion for: omarchy-shell hazem.battery.display <command> [args...]

_omarchy_battery_display_completions() {
    local cur prev words cword
    words=("${COMP_WORDS[@]}")
    cword=$COMP_CWORD
    cur="${COMP_WORDS[cword]}"
    prev="${COMP_WORDS[cword-1]}"

    # Only trigger after `omarchy-shell hazem.battery.display`
    if (( cword < 3 )); then
        return 0
    fi
    if [[ "${words[1]}" != "hazem.battery.display" ]]; then
        return 0
    fi

    local commands="open close show hide toggle state diagnose doctor exportConfig cycleHz stepHz toggleHz resetHz boostHz applyProfile toggleMirror toggleNightlight setNightlightTemp identify project projectCommit projectMode rotate sendWindow sendWorkspace setBrightness setEdgesCrossing applyPreset savePreset renamePreset duplicatePreset deletePreset unlockPreset listPresets"

    if (( cword == 3 )); then
        COMPREPLY=( $(compgen -W "$commands" -- "$cur") )
        return 0
    fi

    local cmd="${words[3]}"
    case "$cmd" in
        applyProfile)
            COMPREPLY=( $(compgen -W "ac battery lowBattery auto" -- "$cur") )
            ;;
        projectMode)
            if (( cword == 4 )); then
                COMPREPLY=( $(compgen -W "extend mirror internal external" -- "$cur") )
            elif (( cword == 5 )); then
                COMPREPLY=( $(compgen -W "left right up down" -- "$cur") )
            fi
            ;;
        setEdgesCrossing)
            COMPREPLY=( $(compgen -W "true false on off" -- "$cur") )
            ;;
        setNightlightTemp)
            COMPREPLY=( $(compgen -W "2500 3000 3500 4000 4500 5000 5500 6000" -- "$cur") )
            ;;
        cycleHz|stepHz|toggleHz|resetHz|boostHz|rotate|sendWindow|sendWorkspace|setBrightness)
            if (( cword == 4 )); then
                local mons="focused all"
                if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
                    mons="$mons $(hyprctl monitors -j 2>/dev/null | jq -r '.[].name' 2>/dev/null)"
                fi
                COMPREPLY=( $(compgen -W "$mons" -- "$cur") )
            elif [[ "$cmd" == "boostHz" && $cword -eq 5 ]]; then
                COMPREPLY=( $(compgen -W "30 60 120" -- "$cur") )
            elif [[ "$cmd" == "stepHz" && $cword -eq 5 ]]; then
                COMPREPLY=( $(compgen -W "-1 1" -- "$cur") )
            elif [[ "$cmd" == "rotate" && $cword -eq 5 ]]; then
                COMPREPLY=( $(compgen -W "0 90 180 270" -- "$cur") )
            elif [[ "$cmd" == "setBrightness" && $cword -eq 5 ]]; then
                COMPREPLY=( $(compgen -W "10 25 50 75 100" -- "$cur") )
            fi
            ;;
        applyPreset|renamePreset|duplicatePreset|deletePreset)
            if (( cword == 4 )) && command -v jq >/dev/null 2>&1; then
                local presets
                presets=$(omarchy-shell -q hazem.battery.display listPresets 2>/dev/null | jq -r '.[].name' 2>/dev/null)
                COMPREPLY=( $(compgen -W "$presets" -- "$cur") )
            fi
            ;;
    esac
}

complete -F _omarchy_battery_display_completions omarchy-shell

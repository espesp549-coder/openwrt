cd "$(dirname "$0")"; kill $(cat old.pid new.pid pids) 2>/dev/null; sleep .5

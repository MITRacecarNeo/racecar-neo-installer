# shellcheck shell=bash
# The racecar tool on a car whose student folder is student_ws, jupyter_ws, or a link to it.

# A car in $SB/car: ssh runs the command here, with /home/racecar inside the sandbox.
# While $SB/state/record exists, it only notes the commands after the folder lookup.
_car() { # student_ws|jupyter_ws|linked|none
    local real=$1
    [ "$1" = linked ] && real=student_ws
    mkdir -p "$SB/car" "$SB/mine/labs" "$SB/mine/library"
    if [ "$1" != none ]; then
        mkdir -p "$SB/car/$real/programs" "$SB/car/$real/team1/labs"
        echo mine > "$SB/car/$real/programs/wall.py"
        echo old > "$SB/car/$real/team1/labs/lab.py"
    fi
    [ "$1" = linked ] && ln -s student_ws "$SB/car/jupyter_ws"
    cat > "$SB/bin/ssh" <<'EOF'
#!/bin/bash
while [ "${1#-}" != "$1" ]; do [ "$1" = -l ] && shift; shift; done
echo "$*" >> "$SB/state/ssh_calls"
case "$1" in 10.0.0.5|racecar@10.0.0.5) shift ;; *) exit 255 ;; esac
case "$1" in "for d in "*) ;; *) [ -f "$SB/state/record" ] && exit 0 ;; esac
exec bash -c "$(printf '%s' "$*" | sed "s#/home/racecar#$SB/car#g")"
EOF
    chmod +x "$SB/bin/ssh"
    echo "new text" > "$SB/mine/labs/lab.py"
    echo lib > "$SB/mine/library/racecar_core.py"
    export RACECAR_CONFIG_LOADED=TRUE RACECAR_ABSOLUTE_PATH="$SB/mine" RACECAR_IP=10.0.0.5 RACECAR_TEAM=team1
    # shellcheck disable=SC1091
    . "$SCRIPTS_SRC/racecar_tool.sh"
}

_backup_holds() { # folder name
    local d
    d=$(echo "$SB/mine/.backup"/*)
    assert_file "$d/info.txt"
    assert_contains "$d/$1/programs/wall.py" mine
    assert_contains "$d/$1/team1/labs/lab.py" old
}

test_car_backup_new_car() {
    _car linked
    racecar backup
    _backup_holds student_ws
    assert_no_file "$(echo "$SB/mine/.backup"/*)/jupyter_ws"
}

test_car_backup_older_car() { _car jupyter_ws; racecar backup; _backup_holds jupyter_ws; }

test_car_backup_with_two_real_folders() {
    _car student_ws
    mkdir -p "$SB/car/jupyter_ws"
    echo older > "$SB/car/jupyter_ws/maze.py"
    racecar backup
    _backup_holds student_ws
    assert_contains "$(echo "$SB/mine/.backup"/*)/jupyter_ws/maze.py" older
}

test_car_backup_after_the_car_was_updated() {
    _car jupyter_ws
    racecar sync all
    mv "$SB/car/jupyter_ws" "$SB/car/student_ws"
    ln -s student_ws "$SB/car/jupyter_ws"
    racecar backup
    local d
    d=$(echo "$SB/mine/.backup"/*)
    assert_contains "$d/student_ws/programs/wall.py" mine
    assert_contains "$d/student_ws/team1/labs/lab.py" new
}

_sync_and_setup() { # folder name
    racecar sync all
    assert_contains "$SB/car/$1/team1/labs/lab.py" new
    assert_file "$SB/car/$1/team1/library/racecar_core.py"
    export RACECAR_TEAM=team2
    racecar setup
    assert_contains "$SB/car/$1/team2/labs/lab.py" new
}

test_car_sync_new_car() { _car student_ws; _sync_and_setup student_ws; assert_no_file "$SB/car/jupyter_ws"; }

test_car_sync_older_car() { _car jupyter_ws; _sync_and_setup jupyter_ws; assert_no_file "$SB/car/student_ws"; }

# Every car on its own Wi-Fi has the same address.
test_car_setup_after_a_change_of_car() {
    _car student_ws
    racecar sync all
    mv "$SB/car" "$SB/first_car"
    _car jupyter_ws
    export RACECAR_TEAM=team2
    racecar setup
    assert_contains "$SB/car/jupyter_ws/team2/labs/lab.py" new
    assert_no_file "$SB/car/student_ws"
}

test_car_setup_never_makes_the_student_folder() {
    _car none
    _racecar_car_folder() { export RACECAR_CAR_FOLDER=/home/racecar/student_ws; }
    if racecar setup; then fail "setup passed without a student folder"; fi
    assert_no_file "$SB/car/student_ws"
}

test_car_remove_and_connect_use_the_folder_found() {
    local name
    for name in student_ws jupyter_ws; do
        export SB="$SB/$name"
        mkdir -p "$SB/bin" "$SB/state"
        PATH="$SB/bin:$PATH"
        _car "$name"
        touch "$SB/state/record"
        echo y | racecar remove
        racecar connect
        assert_contains "$SB/state/ssh_calls" "cd /home/racecar/$name/ && .* team1$"
        assert_contains "$SB/state/ssh_calls" "cd /home/racecar/$name/team1 && "
        SB=$(dirname "$SB")
    done
}

test_car_without_a_folder_or_connection() {
    _car none
    if racecar backup > "$SB/out"; then fail "backup passed without a folder"; fi
    assert_contains "$SB/out" "no student folder"
    export RACECAR_IP=10.0.0.9
    if racecar backup > "$SB/out"; then fail "backup passed without a car"; fi
    assert_contains "$SB/out" "could not connect"
    export RACECAR_IP=""
    if racecar remove </dev/null > "$SB/out"; then fail "remove passed without an address"; fi
    assert_contains "$SB/out" "could not connect"
    assert_no_file "$SB/mine/.backup"
}

test_car_commands_on_this_computer_do_not_connect() {
    _car linked
    racecar cd
    racecar test
    assert_no_file "$SB/state/ssh_calls"
}

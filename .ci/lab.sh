start; stop warm; . .ci/todo.sh out
unset MallocLargeCache; open build/Ridgeline.app --args --test; sleep 20; p=$(pgrep -x Ridgeline); ps eww -p $p | tr ' ' '\n' | grep Malloc >> $log; footprint -p $p | sed -n 2,8p >> $log; pkill -x Ridgeline

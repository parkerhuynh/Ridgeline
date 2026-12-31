O=out
for k in 1 2 3; do [ $k = 3 ] && { open -a TextEdit README.md; sleep 3; }; . .ci/todo.sh out; for p in typing added checked; do mv out/run-todo-$p.png out/run-todo$k-$p.png; done; echo "round $k" >> $log; done
pkill -x TextEdit; . .ci/after.sh out; . .ci/moves.sh out; rm -f out/run-*[a-z].png.bak; . .ci/todo.sh out; echo "round 4" >> $log
ls out | grep png | grep -v todo | sed 's#^#out/#' | xargs rm -f

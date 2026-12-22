#!/bin/sh
# Cinnamon membaca CINNAMON_SLOWDOWN_FACTOR saat start (environment.js ->
# St.Settings.slow_down_factor) untuk memperlambat semua animasi St/Tweener.
# cinnamon-launcher memanggil `cinnamon` lewat PATH, jadi wrapper ini menjaga
# faktor 2x tetap berlaku juga saat Cinnamon di-restart (--replace).
export CINNAMON_SLOWDOWN_FACTOR="${CINNAMON_SLOWDOWN_FACTOR:-2}"
exec /usr/bin/cinnamon "$@"

#!/bin/zsh
set -eu
cd "${0:A:h}"
./SaveKey.command
exec ./Compare.command --live

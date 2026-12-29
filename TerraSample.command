#!/bin/zsh
set -eu
cd "${0:A:h}"
if [[ ! -f .env.local || -L .env.local ]];then
    echo "请先用 SaveKey.command 保存专用密钥。"
    exit 1
fi
exec ./run.command --terra-sample

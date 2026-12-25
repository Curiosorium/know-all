#!/bin/bash
set -eu
cd "$(dirname "$0")"
open -a Safari "$PWD/app/index.html"

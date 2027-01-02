#!/bin/bash

set -xeo pipefail

cd "`dirname "$0"`/src"
stylua --syntax LuaJit --indent-type spaces *.lua scenes/*.lua

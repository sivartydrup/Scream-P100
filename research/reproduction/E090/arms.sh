#!/bin/bash
# E090-r01 arm definitions, sourced by run_arm.sh and run_pair.sh.
# usage: arm_params A|B|C|D|E|F   -> sets SPEC, LOOKUP, EXTRA
arm_params() {
  case "$1" in
    A) SPEC=4;  LOOKUP=15; EXTRA=() ;;
    B) SPEC=8;  LOOKUP=15; EXTRA=() ;;
    C) SPEC=15; LOOKUP=15; EXTRA=() ;;
    D) SPEC=4;  LOOKUP=0;  EXTRA=() ;;
    E) SPEC=4;  LOOKUP=15; EXTRA=(FNX_MTP_EXPERTS=q4_0) ;;
    F) SPEC=4;  LOOKUP=15; EXTRA=(FNX_DRAFT_ADAPT=0) ;;
    *) echo "arm: unknown arm $1" >&2; return 2 ;;
  esac
}

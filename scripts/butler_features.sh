# shellcheck shell=bash
# Sourced by scripts/butler_run.sh (GitHub) and scripts/local_run.sh (this Mac):
# the feature briefs of briefs/butler/ and the role personas each one concerns.
BUTLER_FEATURES="roles-tour butler-chat household-ops staff-requests calendar-comms travel-bookings finance family-identity youth properties-issues"
personas_for() {
  case "$1" in
    roles-tour)        echo butler-principal,butler-family,butler-teen,butler-child,butler-hm,butler-staff,butler-office ;;
    butler-chat)       echo butler-principal,butler-family,butler-teen,butler-child,butler-hm,butler-staff,butler-office ;;
    household-ops)     echo butler-principal,butler-family,butler-teen,butler-child,butler-hm,butler-staff,butler-office ;;
    staff-requests)    echo butler-principal,butler-hm,butler-staff,butler-office ;;
    calendar-comms)    echo butler-principal,butler-family,butler-hm,butler-office ;;
    travel-bookings)   echo butler-principal,butler-family,butler-teen,butler-hm,butler-office ;;
    finance)           echo butler-principal,butler-family,butler-teen,butler-hm,butler-office ;;
    family-identity)   echo butler-principal,butler-family,butler-teen,butler-office ;;
    youth)             echo butler-child,butler-teen,butler-principal,butler-family,butler-office ;;
    properties-issues) echo butler-principal,butler-hm,butler-staff,butler-office ;;
    *) return 1 ;;
  esac
}

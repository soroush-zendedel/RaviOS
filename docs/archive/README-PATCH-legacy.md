# Fix: oneclick empty status then exit on clean system

Cause: set -e + latest_identity returning 1.
Fix: return 0 when empty; show first-time menu.

cp scripts/ravios-oneclick.sh ~/Desktop/RaviOS/scripts/
sudo ./scripts/ravios-oneclick.sh

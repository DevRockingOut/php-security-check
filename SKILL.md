---
name: php-security-check
description: Check PHP is patched and on a supported branch. Use before/while setting up, upgrading or deploying anything running PHP (WordPress, Laravel, Docker PHP images, hosting choice).
---

# PHP security check

Run once per task (not on every message). Never hardcode version numbers - always use live data.

1. **Run the script** (PowerShell), picking the mode that fits:
   - Docker Compose project: `& "$HOME\.claude\skills\php-security-check\check-php.ps1" -Service <service>` (default `wordpress`, run from the compose folder)
   - Container: `-Container <name>` · Local PHP: `-Local` · Host / no runtime yet: `-Version X.Y.Z`
   - Planning a new setup (nothing running yet): skip the script; fetch `https://www.php.net/releases/states.php?json` and pick the newest `stable` branch, and confirm the chosen image actually ships its latest patch.
2. **One `standard` WebSearch** for actively exploited PHP CVEs / the latest PHP security release this month, to catch mitigations php.net's JSON doesn't show (e.g. ini workarounds while images lag behind).
3. **WordPress projects:** if WP-CLI is available, also run `wp core check-update` and `wp plugin list --update=available` (most WP hacks come via plugins).
4. **Report** in a short table: running version, latest patch, branch EOL, status, ini items marked REVIEW, and any mitigation from step 2. Note that `display_errors=On` is fine for local dev but not production.
5. **Do not change** images, php.ini or plugins without the user's approval - propose the fix.

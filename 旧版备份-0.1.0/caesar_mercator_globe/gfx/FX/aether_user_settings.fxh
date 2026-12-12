# True Globe user setting. 1 = day/night cycle, 0 = permanent daylight.
# Fully exit and relaunch EU4 after changing this value.
# Cloud and lunar animation keep using the shared visual clock.
Code
[[
#ifndef AETHER_USER_SETTINGS
#define AETHER_USER_SETTINGS
#ifndef AG_ENABLE_DAY_NIGHT
#define AG_ENABLE_DAY_NIGHT 1
#endif
#endif
]]

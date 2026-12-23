/* zephyr-gps-tracker — empty app skeleton.
 *
 * This is intentionally minimal: a boot log and a idle loop. The tracker
 * pipeline (GNSS acquisition → threshold → 1 Hz logging → NOR journal →
 * USB export) is built in the steps described in docs/BRAINSTORMING.2.md.
 */

#include <zephyr/kernel.h>
#include <zephyr/logging/log.h>

LOG_MODULE_REGISTER(main);

int main(void)
{
    LOG_INF("zephyr-gps-tracker boot");

    while (1) {
        k_sleep(K_SECONDS(2));
    }

    return 0;
}

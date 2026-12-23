/* zephyr-gps-tracker — empty app skeleton.
 *
 * Minimal for now: a boot log and a heartbeat, so a flashed board is
 * verifiable over the console without a debugger. The tracker pipeline
 * (GNSS acquisition → threshold → 1 Hz logging → NOR journal → USB
 * export) is built in the steps described in docs/BRAINSTORMING.2.md.
 */

#include <zephyr/kernel.h>
#include <zephyr/logging/log.h>

LOG_MODULE_REGISTER(main);

int main(void)
{
	LOG_INF("zephyr-gps-tracker boot");

	uint32_t uptime_s = 0;
	while (1) {
		k_sleep(K_SECONDS(5));
		uptime_s += 5;
		LOG_INF("heartbeat: %u s", uptime_s);
	}
}

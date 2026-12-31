#include <limits.h>
#include <mntent.h>
#include <stdlib.h>
#include <string.h>

/* BusyBox finds the filesystem of a file by the device number, but all filesystems of jswasi have the same.
 * Compare paths. */
struct mntent *__wrap_find_mount_point(const char *name, int subdir_too) {
	static struct mntent m, found;
	static char line[PATH_MAX + 256], best[PATH_MAX + 256];
	char path[PATH_MAX];
	size_t length = 0;
	if (!realpath(name, path)) return NULL;
	FILE *f = setmntent("/proc/mounts", "r");
	if (!f) return NULL;
	while (getmntent_r(f, &m, line, sizeof line)) {
		size_t n = strcmp(m.mnt_dir, "/") ? strlen(m.mnt_dir) : 0;
		if (strncmp(path, m.mnt_dir, n) || (path[n] && path[n] != '/') || n + 1 <= length) continue;
		if (!subdir_too && strcmp(path, m.mnt_dir)) continue;
		length = n + 1;
		memcpy(best, line, sizeof best);
		found = m;
		found.mnt_fsname += best - line; found.mnt_dir += best - line;
		found.mnt_type += best - line; found.mnt_opts += best - line;
	}
	endmntent(f);
	return length ? &found : NULL;
}

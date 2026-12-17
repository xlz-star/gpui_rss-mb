// 同步文件接口缺少原子替换。两个路径均为以 NUL 结尾的 UTF-8，且必须位于同一目录。
#include <errno.h>
#include <stdio.h>
#ifdef _WIN32
#include <windows.h>
#include <stdlib.h>

static wchar_t *wide_name(const char *path) {
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
    if (!n) return NULL;
    wchar_t *name = malloc((size_t)n * sizeof(*name));
    if (name && !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, name, n)) {
        free(name);
        return NULL;
    }
    return name;
}
#endif

int rss_replace_file(const char *from, const char *to) {
#ifdef _WIN32
    wchar_t *src = wide_name(from), *dst = wide_name(to);
    int result = ERROR_INVALID_NAME;
    if (src && dst) {
        result = MoveFileExW(src, dst, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)
            ? 0 : (int)GetLastError();
    }
    free(src);
    free(dst);
    return result;
#else
    return rename(from, to) == 0 ? 0 : errno;
#endif
}

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winternl.h>
#include <stdint.h>
#include <stdbool.h>
#include <wchar.h>

// These NT file options are not in every version of the user-mode SDK.
#ifndef FILE_OPEN_REPARSE_POINT
#define FILE_OPEN_REPARSE_POINT 0x00200000
#endif
#ifndef FILE_NON_DIRECTORY_FILE
#define FILE_NON_DIRECTORY_FILE 0x00000040
#endif
#ifndef FILE_SYNCHRONOUS_IO_NONALERT
#define FILE_SYNCHRONOUS_IO_NONALERT 0x00000020
#endif
#ifndef FILE_DIRECTORY_FILE
#define FILE_DIRECTORY_FILE 0x00000001
#endif

static const DWORD share = FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE;

static intptr_t checkedHandle(HANDLE file, bool directory) {
    BY_HANDLE_FILE_INFORMATION info;
    if (file == INVALID_HANDLE_VALUE) return -1;
    if (GetFileType(file) == FILE_TYPE_DISK && GetFileInformationByHandle(file, &info) &&
        !(info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) &&
        !!(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == directory)
        return (intptr_t)file;
    CloseHandle(file);
    return -1;
}

intptr_t swiftXMLOpenRoot(const char *path) {
    WCHAR wide[32768];
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide, 32768)) return -1;
    // Foundation file URLs can include a slash before the drive letter.
    WCHAR *drive = wide + (wide[0] == L'/');
    if (!((drive[0] >= L'A' && drive[0] <= L'Z') || (drive[0] >= L'a' && drive[0] <= L'z')) ||
        drive[1] != L':' || (drive[2] != L'/' && drive[2] != L'\\')) return -1;
    HANDLE root = CreateFileW(drive, FILE_TRAVERSE | FILE_READ_ATTRIBUTES, share, NULL,
        OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    return checkedHandle(root, true);
}

intptr_t swiftXMLOpenChild(intptr_t parent, const char *name, bool directory) {
    WCHAR wide[256];
    int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, name, -1, wide, 256);
    if (length <= 1 || wcspbrk(wide, L"/\\:") || !wcscmp(wide, L".") || !wcscmp(wide, L"..")) return -1;
    // Keep every lookup relative to the already opened directory. Never
    // follow junctions or symlinks, including when a component is replaced.
    UNICODE_STRING component = { (USHORT)((length-1)*sizeof(WCHAR)), (USHORT)(length*sizeof(WCHAR)), wide };
    OBJECT_ATTRIBUTES attributes = {0};
    attributes.Length = sizeof(attributes);
    attributes.RootDirectory = (HANDLE)parent;
    attributes.ObjectName = &component;
    attributes.Attributes = OBJ_CASE_INSENSITIVE;
    IO_STATUS_BLOCK status;
    HANDLE file;
    ULONG options = FILE_OPEN_REPARSE_POINT | FILE_SYNCHRONOUS_IO_NONALERT |
        (directory ? FILE_DIRECTORY_FILE : FILE_NON_DIRECTORY_FILE);
    ACCESS_MASK access = SYNCHRONIZE | FILE_READ_ATTRIBUTES | (directory ? FILE_TRAVERSE : FILE_READ_DATA);
    if (NtOpenFile(&file, access, &attributes, &status, share, options) < 0) return -1;
    return checkedHandle(file, directory);
}

void swiftXMLCloseFile(intptr_t fd) { CloseHandle((HANDLE)fd); }

int swiftXMLReadFileChunk(intptr_t fd, uint8_t *bytes, int count) {
    DWORD received;
    return ReadFile((HANDLE)fd, bytes, (DWORD)count, &received, NULL) ? (int)received : -1;
}
#endif

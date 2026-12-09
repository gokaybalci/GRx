// Redirect calls to C functions (by symbol name) in every loaded image except GRx itself, by rewriting
// the images' symbol pointer slots (__got / __la_symbol_ptr). Works regardless of whether iOS honors
// dyld interposing for this signing setup. Used for the keychain fix.
#import "IGT.h"
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <sys/mman.h>
#include <string.h>

static IGTRebinding gRebindings[8];
static int gRebindingCount;
static const struct mach_header *gSelfImage;

static void IGTWriteSlot(void **slot, void *value, BOOL readOnlySegment) {
    if (!readOnlySegment) { *slot = value; return; }
    // __DATA_CONST / __AUTH_CONST are read-only after launch: open the page just long enough to write.
    uintptr_t page = (uintptr_t)slot & ~(uintptr_t)(PAGE_SIZE - 1);
    if (mprotect((void *)page, PAGE_SIZE, PROT_READ | PROT_WRITE) != 0) {
        static dispatch_once_t once; // the slot stays unpatched: say so once instead of failing silently
        dispatch_once(&once, ^{ IGTLog(@"rebind: a read-only symbol slot can't be written; that call isn't redirected"); });
        return;
    }
    *slot = value;
    mprotect((void *)page, PAGE_SIZE, PROT_READ);
}

static void IGTRebindImage(const struct mach_header *header, intptr_t slide) {
    if (header == gSelfImage || header->magic != MH_MAGIC_64) return;
    const struct mach_header_64 *mh = (const struct mach_header_64 *)header;
    const struct segment_command_64 *linkedit = NULL;
    const struct symtab_command *symtab = NULL;
    const struct dysymtab_command *dysymtab = NULL;
    uintptr_t cmd = (uintptr_t)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, cmd += ((const struct load_command *)cmd)->cmdsize) {
        const struct load_command *lc = (const struct load_command *)cmd;
        if (lc->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)lc)->segname, SEG_LINKEDIT))
            linkedit = (const struct segment_command_64 *)lc;
        else if (lc->cmd == LC_SYMTAB) symtab = (const struct symtab_command *)lc;
        else if (lc->cmd == LC_DYSYMTAB) dysymtab = (const struct dysymtab_command *)lc;
    }
    if (!linkedit || !symtab || !dysymtab || !dysymtab->nindirectsyms) return;

    uintptr_t base = (uintptr_t)slide + linkedit->vmaddr - linkedit->fileoff;
    const struct nlist_64 *symbols = (const struct nlist_64 *)(base + symtab->symoff);
    const char *strings = (const char *)(base + symtab->stroff);
    const uint32_t *indirect = (const uint32_t *)(base + dysymtab->indirectsymoff);

    cmd = (uintptr_t)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, cmd += ((const struct load_command *)cmd)->cmdsize) {
        const struct segment_command_64 *seg = (const struct segment_command_64 *)cmd;
        if (seg->cmd != LC_SEGMENT_64 || (strcmp(seg->segname, "__DATA") && strcmp(seg->segname, "__DATA_CONST")
                                          && strcmp(seg->segname, "__AUTH_CONST"))) continue;
        BOOL readOnly = strcmp(seg->segname, "__DATA") != 0;
        const struct section_64 *sect = (const struct section_64 *)(seg + 1);
        for (uint32_t j = 0; j < seg->nsects; j++) {
            uint32_t type = sect[j].flags & SECTION_TYPE;
            if (type != S_LAZY_SYMBOL_POINTERS && type != S_NON_LAZY_SYMBOL_POINTERS) continue;
            void **slots = (void **)((uintptr_t)slide + sect[j].addr);
            const uint32_t *slotSymbols = indirect + sect[j].reserved1;
            for (uint64_t k = 0; k < sect[j].size / sizeof(void *); k++) {
                uint32_t index = slotSymbols[k];
                if (index & (INDIRECT_SYMBOL_ABS | INDIRECT_SYMBOL_LOCAL) || index >= symtab->nsyms) continue;
                const char *name = strings + symbols[index].n_un.n_strx;
                if (name[0] != '_') continue;
                for (int r = 0; r < gRebindingCount; r++)
                    if (!strcmp(name + 1, gRebindings[r].name) && slots[k] != gRebindings[r].replacement)
                        IGTWriteSlot(&slots[k], gRebindings[r].replacement, readOnly);
            }
        }
    }
}

void IGTRebindSymbols(const IGTRebinding *rebindings, int count) {
    for (int i = 0; i < count && gRebindingCount < 8; i++) gRebindings[gRebindingCount++] = rebindings[i];
    Dl_info info;
    if (dladdr((const void *)IGTRebindImage, &info)) gSelfImage = (const struct mach_header *)info.dli_fbase;
    // Called now for every loaded image, and later for any image loaded afterwards.
    _dyld_register_func_for_add_image(IGTRebindImage);
}

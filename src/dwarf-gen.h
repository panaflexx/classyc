/* dwarf-gen.h — Minimal DWARF4 debug section generator for b2obj.
   Produces .debug_info, .debug_abbrev, .debug_line, .debug_str
   from MIR debug info tables (mir-dbinfo.h).

   Designed for: GDB single-stepping and `print` of variables.
   DWARF version 4 (most widely supported). */

#ifndef DWARF_GEN_H
#define DWARF_GEN_H

#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

/* A simple growable byte buffer. */
typedef struct {
    uint8_t *data;
    size_t   len;
    size_t   cap;
} dwbuf_t;

static void dwbuf_init(dwbuf_t *b) { b->data = NULL; b->len = 0; b->cap = 0; }
static void dwbuf_free(dwbuf_t *b) { free(b->data); b->data = NULL; b->len = b->cap = 0; }
static void dwbuf_grow(dwbuf_t *b, size_t need) {
    if (b->len + need <= b->cap) return;
    size_t nc = b->cap ? b->cap * 2 : 256;
    while (nc < b->len + need) nc *= 2;
    b->data = realloc(b->data, nc);
    b->cap = nc;
}
static void dwbuf_u8(dwbuf_t *b, uint8_t v) {
    dwbuf_grow(b, 1); b->data[b->len++] = v;
}
static void dwbuf_u16(dwbuf_t *b, uint16_t v) {
    dwbuf_grow(b, 2); memcpy(b->data + b->len, &v, 2); b->len += 2;
}
static void dwbuf_u32(dwbuf_t *b, uint32_t v) {
    dwbuf_grow(b, 4); memcpy(b->data + b->len, &v, 4); b->len += 4;
}
static void dwbuf_u64(dwbuf_t *b, uint64_t v) {
    dwbuf_grow(b, 8); memcpy(b->data + b->len, &v, 8); b->len += 8;
}
static void dwbuf_bytes(dwbuf_t *b, const void *p, size_t n) {
    dwbuf_grow(b, n); memcpy(b->data + b->len, p, n); b->len += n;
}
/* DWARF unsigned LEB128 */
static void dwbuf_uleb(dwbuf_t *b, uint64_t v) {
    do {
        uint8_t byte = v & 0x7f;
        v >>= 7;
        if (v) byte |= 0x80;
        dwbuf_u8(b, byte);
    } while (v);
}
/* DWARF signed LEB128 */
static void dwbuf_sleb(dwbuf_t *b, int64_t v) {
    int more = 1;
    while (more) {
        uint8_t byte = v & 0x7f;
        v >>= 7;
        if ((v == 0 && !(byte & 0x40)) || (v == -1 && (byte & 0x40)))
            more = 0;
        else
            byte |= 0x80;
        dwbuf_u8(b, byte);
    }
}
/* DWARF string (null-terminated in buffer) */
static void dwbuf_str(dwbuf_t *b, const char *s) {
    size_t n = strlen(s) + 1;
    dwbuf_bytes(b, s, n);
}
/* Patch a u32 at a given offset */
static void dwbuf_patch_u32(dwbuf_t *b, size_t off, uint32_t v) {
    memcpy(b->data + off, &v, 4);
}

/* ---- DWARF4 constants ---- */
/* Tags */
#define DW_TAG_compile_unit     0x11
#define DW_TAG_subprogram       0x2e
#define DW_TAG_formal_parameter 0x05
#define DW_TAG_variable         0x34
#define DW_TAG_base_type        0x24
#define DW_TAG_pointer_type     0x0f
#define DW_TAG_structure_type   0x13
#define DW_TAG_member           0x0d
#define DW_TAG_array_type       0x01
#define DW_TAG_subrange_type    0x21
#define DW_TAG_enumeration_type 0x04
#define DW_TAG_enumerator       0x28
#define DW_TAG_typedef          0x16
#define DW_TAG_const_type       0x26
#define DW_TAG_volatile_type    0x35
#define DW_TAG_union_type       0x17
#define DW_TAG_subroutine_type  0x15
#define DW_TAG_unspecified_parameters 0x18
#define DW_TAG_restrict_type    0x37
#define DW_TAG_unspecified_type 0x3b

/* Attributes */
#define DW_AT_name              0x03
#define DW_AT_stmt_list         0x10
#define DW_AT_low_pc            0x11
#define DW_AT_high_pc           0x12
#define DW_AT_language          0x13
#define DW_AT_comp_dir          0x1b
#define DW_AT_producer          0x25
#define DW_AT_byte_size         0x0b
#define DW_AT_bit_size          0x0d
#define DW_AT_bit_offset        0x0c  /* DWARF4 style */
#define DW_AT_encoding          0x3e
#define DW_AT_type              0x49
#define DW_AT_data_member_location 0x38
#define DW_AT_decl_file         0x3a
#define DW_AT_decl_line         0x3b
#define DW_AT_location          0x02
#define DW_AT_frame_base        0x40
#define DW_AT_external          0x3f
#define DW_AT_const_value       0x1c
#define DW_AT_count             0x37
#define DW_AT_upper_bound       0x2f

/* Forms */
#define DW_FORM_addr            0x01
#define DW_FORM_data1           0x0b
#define DW_FORM_data2           0x05
#define DW_FORM_data4           0x06
#define DW_FORM_data8           0x07
#define DW_FORM_string          0x08
#define DW_FORM_sec_offset      0x17
#define DW_FORM_ref4            0x13
#define DW_FORM_flag_present    0x19
#define DW_FORM_exprloc         0x18
#define DW_FORM_udata           0x0f
#define DW_FORM_sdata           0x0d

/* Children flag */
#define DW_CHILDREN_yes 1
#define DW_CHILDREN_no  0

/* Languages */
#define DW_LANG_C11 0x001d

/* Location ops */
#define DW_OP_fbreg  0x91
#define DW_OP_addr   0x03
#define DW_OP_reg0   0x50  /* DW_OP_reg0..reg31 */
#define DW_OP_breg0  0x70  /* DW_OP_breg0..breg31: base reg + SLEB offset */
#define DW_OP_regx   0x90  /* ULEB reg number */
#define DW_OP_bregx  0x92  /* ULEB reg number + SLEB offset */
#define DW_OP_deref  0x06
#define DW_OP_plus_uconst 0x23  /* ULEB constant added to top of stack */
#define DW_OP_call_frame_cfa 0x9c

/* Line number standard opcodes */
#define DW_LNS_copy            1
#define DW_LNS_advance_pc      2
#define DW_LNS_advance_line    3
#define DW_LNS_set_file        4
#define DW_LNS_set_column      5
#define DW_LNS_negate_stmt     6
#define DW_LNS_const_add_pc    8
#define DW_LNS_fixed_advance_pc 9

/* Extended opcodes */
#define DW_LNE_end_sequence    1
#define DW_LNE_set_address     2
#define DW_LNE_define_file     3

/* Base-type encodings */
#define DW_ATE_address      0x01
#define DW_ATE_boolean      0x02
#define DW_ATE_float        0x04
#define DW_ATE_signed       0x05
#define DW_ATE_signed_char  0x06
#define DW_ATE_unsigned     0x07
#define DW_ATE_unsigned_char 0x08
#define DW_ATE_UTF          0x10

/* ---- .debug_frame (CFI) ----
   MIR's FP prologue is not a classic push %rbp; gdb's heuristic often fails
   and backtraces stall in frame 0.  Emit a template CIE/FDE so
   DW_OP_call_frame_cfa (used as DW_AT_frame_base in b2obj) works and
   unwind can leave JIT/AOT frames. */

enum {
  DW_CFA_nop = 0x00,
  DW_CFA_advance_loc1 = 0x02, /* u8 delta */
  DW_CFA_advance_loc2 = 0x03, /* u16 delta */
  DW_CFA_advance_loc4 = 0x04, /* u32 delta */
  DW_CFA_same_value = 0x08,   /* ULEB reg */
  DW_CFA_remember_state = 0x0a,
  DW_CFA_restore_state = 0x0b,
  DW_CFA_def_cfa = 0x0c,      /* ULEB reg, ULEB offset */
  DW_CFA_def_cfa_register = 0x0d, /* ULEB reg */
  DW_CFA_def_cfa_offset = 0x0e,   /* ULEB offset */
  DW_CFA_advance_loc = 0x40,  /* low 6 bits = code delta */
  DW_CFA_offset = 0x80        /* low 6 bits = reg; ULEB factored offset */
};

/* One function's machine code for CFI generation. */
typedef struct {
  const uint8_t *code; /* may be NULL → CIE-default FDE only */
  size_t code_len;
  size_t text_offset;  /* addend for ABS64 reloc of FDE initial_location */
} dwarf_frame_func_t;

/* Relocation slot for an 8-byte absolute address in .debug_frame (FDE
   initial_location).  Caller maps these to ELF RELA or Mach-O UNSIGNED. */
typedef struct {
  size_t offset;   /* offset within .debug_frame */
  int64_t addend;  /* .text section offset of the function */
  int cie_ptr;     /* 1: a 4-byte FDE CIE pointer, ADDEND bytes into this
                      object's .debug_frame (ELF needs it relocated, as the
                      linker concatenates the sections; Mach-O does not) */
} dwarf_frame_reloc_t;

#if defined(__aarch64__) || defined(__arm64__)
static uint32_t dwarf_a64_insn (const uint8_t *code, size_t at) {
  return (uint32_t) code[at] | (uint32_t) code[at + 1] << 8 | (uint32_t) code[at + 2] << 16
         | (uint32_t) code[at + 3] << 24;
}

/* Move the CFI location from *PC to NEW_PC (bytes; code alignment is 4). */
static void dwarf_a64_advance (dwbuf_t *b, size_t *pc, size_t new_pc) {
  size_t delta = (new_pc - *pc) / 4;
  if (delta == 0) return;
  if (delta < 64) {
    dwbuf_u8 (b, (uint8_t) (DW_CFA_advance_loc | delta));
  } else if (delta < 256) {
    dwbuf_u8 (b, DW_CFA_advance_loc1);
    dwbuf_u8 (b, (uint8_t) delta);
  } else if (delta < 65536) {
    dwbuf_u8 (b, DW_CFA_advance_loc2);
    dwbuf_u8 (b, (uint8_t) delta);
    dwbuf_u8 (b, (uint8_t) (delta >> 8));
  } else {
    dwbuf_u8 (b, DW_CFA_advance_loc4);
    dwbuf_u32 (b, (uint32_t) delta);
  }
  *pc = new_pc;
}

/* REG saved at CFA - DIST (DIST a positive multiple of 8). */
static void dwarf_a64_saved (dwbuf_t *b, unsigned reg, uint64_t dist) {
  dwbuf_u8 (b, (uint8_t) (DW_CFA_offset | reg));
  dwbuf_uleb (b, dist / 8);
}

/* `sub sp, sp, #imm` (or `add sp, xN, #imm` when ADD_FROM >= 0): the
   immediate, or -1 if INSN is not that. */
static int64_t dwarf_a64_sp_imm (uint32_t insn, uint32_t base, int rn) {
  if ((insn & 0xFF8003FF) != (base | ((uint32_t) rn << 5))) return -1;
  uint64_t imm = (insn >> 10) & 0xFFF;
  return (int64_t) ((insn >> 22) & 1 ? imm << 12 : imm);
}

/* CFI for one function's code (see the comment in dwarf_emit_debug_frame). */
static void dwarf_a64_frame_insns (dwbuf_t *b, const uint8_t *code, size_t len) {
  if (len < 16) return;
  int64_t n = dwarf_a64_sp_imm (dwarf_a64_insn (code, 0), 0xD100001F, 31); /* sub sp, sp, #N */
  uint32_t str_lr = dwarf_a64_insn (code, 4);
  if (n <= 0 || (n & 7) != 0 || (str_lr & 0xFFC003FF) != 0xF90003FE /* str x30, [sp, #M] */
      || dwarf_a64_insn (code, 8) != 0xF83F6BFD                     /* str x29, [sp, xzr] */
      || dwarf_a64_insn (code, 12) != 0x910003FD)                   /* mov x29, sp */
    return;
  uint64_t m = ((str_lr >> 10) & 0xFFF) * 8;
  if (m >= (uint64_t) n) return;
  size_t pc = 0;
  dwarf_a64_advance (b, &pc, 4);
  dwbuf_u8 (b, DW_CFA_def_cfa_offset);
  dwbuf_uleb (b, (uint64_t) n);
  dwarf_a64_advance (b, &pc, 8);
  dwarf_a64_saved (b, 30, (uint64_t) n - m);
  dwarf_a64_advance (b, &pc, 12);
  dwarf_a64_saved (b, 29, (uint64_t) n);
  dwarf_a64_advance (b, &pc, 16);
  dwbuf_u8 (b, DW_CFA_def_cfa_register);
  dwbuf_uleb (b, 29);
  /* callee-saved registers stored right after the prologue */
  size_t at = 16;
  for (; at + 4 <= len; at += 4) {
    uint32_t insn = dwarf_a64_insn (code, at);
    unsigned rt = insn & 31;
    uint64_t k = ((insn >> 10) & 0xFFF) * 8;
    if ((insn & 0xFFC003E0) != 0xF90003A0 || rt < 19 || rt > 28 || k >= (uint64_t) n) break;
    dwarf_a64_advance (b, &pc, at + 4);
    dwarf_a64_saved (b, rt, (uint64_t) n - k);
  }
  /* epilogues */
  for (; at + 16 <= len; at += 4) {
    if (dwarf_a64_insn (code, at) != 0xAA1D03EA          /* mov x10, x29 */
        || dwarf_a64_insn (code, at + 4) != 0xF87F6BBD)  /* ldr x29, [x29, xzr] */
      continue;
    int64_t n2 = dwarf_a64_sp_imm (dwarf_a64_insn (code, at + 8), 0x9100001F, 10); /* add sp, x10, #N */
    if (n2 != n || dwarf_a64_insn (code, at + 12) != 0xD65F03C0) continue;       /* ret */
    int more = at + 16 < len;
    dwarf_a64_advance (b, &pc, at + 8);
    if (more) dwbuf_u8 (b, DW_CFA_remember_state);
    dwbuf_u8 (b, DW_CFA_def_cfa);
    dwbuf_uleb (b, 10);
    dwbuf_uleb (b, (uint64_t) n);
    dwbuf_u8 (b, DW_CFA_same_value);
    dwbuf_uleb (b, 29);
    dwarf_a64_advance (b, &pc, at + 12);
    dwbuf_u8 (b, DW_CFA_def_cfa_offset); /* sp is the CFA now */
    dwbuf_uleb (b, 0);
    dwbuf_u8 (b, DW_CFA_def_cfa_register);
    dwbuf_uleb (b, 31);
    if (more) {
      dwarf_a64_advance (b, &pc, at + 16);
      dwbuf_u8 (b, DW_CFA_restore_state);
    }
    at += 12;
  }
}
#endif

/* Emit .debug_frame into *out.  On success returns 0 and sets *out / *n_relocs
   (*relocs is malloc'd; free with free()).  Empty func list still emits a CIE. */
static int dwarf_emit_debug_frame (const dwarf_frame_func_t *funcs, size_t n_funcs,
                                   dwbuf_t *out, dwarf_frame_reloc_t **relocs,
                                   size_t *n_relocs) {
  dwbuf_t b;
  dwbuf_init (&b);
  dwarf_frame_reloc_t *R = NULL;
  size_t nR = 0, capR = 0;
#define FR_PUSH(off, add)                                                                    \
  do {                                                                                       \
    if (nR >= capR) {                                                                        \
      capR = capR ? capR * 2 : 16;                                                           \
      R = (dwarf_frame_reloc_t *) realloc (R, capR * sizeof (dwarf_frame_reloc_t));          \
    }                                                                                        \
    R[nR].offset = (off);                                                                    \
    R[nR].addend = (add);                                                                    \
    R[nR].cie_ptr = 0;                                                                       \
    nR++;                                                                                    \
  } while (0)
#define FR_PUSH_CIE(off, cie)                                                                \
  do {                                                                                       \
    FR_PUSH ((off), (int64_t) (cie));                                                        \
    R[nR - 1].cie_ptr = 1;                                                                   \
  } while (0)

#if defined(__x86_64__) || defined(_M_X64)
  /* MIR x86-64 keep_fp prologue (debug / spill-all):
       48 89 6c 24 f8    mov  %rbp, -8(%rsp)
       48 8d 6c 24 f8    lea  -8(%rsp), %rbp
     CIE: CFA = rsp+8, RA at CFA-8.  Matching FDE advances through the two
     5-byte insns.  Non-matching (leaf) FDEs keep CIE defaults. */
  static const uint8_t fp_prologue[]
    = {0x48, 0x89, 0x6c, 0x24, 0xf8, 0x48, 0x8d, 0x6c, 0x24, 0xf8};
  size_t cie_off = b.len, len_pos = b.len;
  dwbuf_u32 (&b, 0);          /* length, backpatched */
  dwbuf_u32 (&b, 0xffffffff); /* CIE id */
  dwbuf_u8 (&b, 1);           /* version */
  dwbuf_u8 (&b, 0);           /* augmentation "" */
  dwbuf_uleb (&b, 1);         /* code_alignment_factor */
  dwbuf_sleb (&b, -8);        /* data_alignment_factor */
  dwbuf_u8 (&b, 16);          /* return address column (rip) */
  dwbuf_u8 (&b, DW_CFA_def_cfa);
  dwbuf_uleb (&b, 7); /* rsp */
  dwbuf_uleb (&b, 8); /* CFA = rsp+8 */
  dwbuf_u8 (&b, DW_CFA_offset | 16);
  dwbuf_uleb (&b, 1); /* ra at CFA + 1*(-8) */
  while ((b.len - len_pos) % 8 != 0) dwbuf_u8 (&b, DW_CFA_nop);
  dwbuf_patch_u32 (&b, len_pos, (uint32_t) (b.len - len_pos - 4));

  for (size_t i = 0; i < n_funcs; i++) {
    const dwarf_frame_func_t *fn = &funcs[i];
    if (fn->code_len == 0) continue;
    size_t fde_len_pos = b.len;
    dwbuf_u32 (&b, 0);
    /* CIE pointer: section-relative offset of CIE (DWARF32 .debug_frame). */
    FR_PUSH_CIE (b.len, cie_off);
    dwbuf_u32 (&b, (uint32_t) cie_off);
    FR_PUSH (b.len, (int64_t) fn->text_offset);
    dwbuf_u64 (&b, 0); /* initial_location (relocated to .text+offset) */
    dwbuf_u64 (&b, (uint64_t) fn->code_len);
    if (fn->code != NULL && fn->code_len >= sizeof (fp_prologue)
        && memcmp (fn->code, fp_prologue, sizeof (fp_prologue)) == 0) {
      dwbuf_u8 (&b, DW_CFA_advance_loc | 5);
      dwbuf_u8 (&b, DW_CFA_offset | 6); /* rbp saved */
      dwbuf_uleb (&b, 2);               /* at CFA + 2*(-8) */
      dwbuf_u8 (&b, DW_CFA_advance_loc | 5);
      dwbuf_u8 (&b, DW_CFA_def_cfa);
      dwbuf_uleb (&b, 6);  /* rbp */
      dwbuf_uleb (&b, 16); /* CFA = rbp+16 */
    }
    while ((b.len - fde_len_pos) % 8 != 0) dwbuf_u8 (&b, DW_CFA_nop);
    dwbuf_patch_u32 (&b, fde_len_pos, (uint32_t) (b.len - fde_len_pos - 4));
  }
#elif defined(__aarch64__) || defined(__arm64__)
  /* CIE: CFA = sp+0, RA in x30: right for leaf functions, which keep no frame.

     A function with a frame starts with MIR's AArch64 prologue
         sub  sp, sp, #N            CFA = sp+N
         str  x30, [sp, #M]         x30 at CFA-N+M
         str  x29, [sp, xzr]        x29 at CFA-N
         mov  x29, sp               CFA = x29+N
     then saves callee-saved registers (str x19..x28, [x29, #K]), and returns
     through
         mov  x10, x29
         ldr  x29, [x29, xzr]       CFA = x10+N, x29 is the caller's again
         add  sp, x10, #N           CFA = sp+0
         ret
     Anything else keeps the CIE rule. */
  size_t cie_off = b.len, len_pos = b.len;
  dwbuf_u32 (&b, 0);
  dwbuf_u32 (&b, 0xffffffff);
  dwbuf_u8 (&b, 1);
  dwbuf_u8 (&b, 0);
  dwbuf_uleb (&b, 4);  /* code_alignment_factor (instruction size) */
  dwbuf_sleb (&b, -8); /* data_alignment_factor */
  dwbuf_u8 (&b, 30);   /* return address register (x30/lr) */
  dwbuf_u8 (&b, DW_CFA_def_cfa);
  dwbuf_uleb (&b, 31); /* sp */
  dwbuf_uleb (&b, 0);  /* CFA = sp+0 */
  while ((b.len - len_pos) % 8 != 0) dwbuf_u8 (&b, DW_CFA_nop);
  dwbuf_patch_u32 (&b, len_pos, (uint32_t) (b.len - len_pos - 4));

  for (size_t i = 0; i < n_funcs; i++) {
    const dwarf_frame_func_t *fn = &funcs[i];
    if (fn->code_len == 0) continue;
    size_t fde_len_pos = b.len;
    dwbuf_u32 (&b, 0);
    FR_PUSH_CIE (b.len, cie_off);
    dwbuf_u32 (&b, (uint32_t) cie_off);
    FR_PUSH (b.len, (int64_t) fn->text_offset);
    dwbuf_u64 (&b, 0);
    dwbuf_u64 (&b, (uint64_t) fn->code_len);
    if (fn->code != NULL) dwarf_a64_frame_insns (&b, fn->code, fn->code_len);
    while ((b.len - fde_len_pos) % 8 != 0) dwbuf_u8 (&b, DW_CFA_nop);
    dwbuf_patch_u32 (&b, fde_len_pos, (uint32_t) (b.len - fde_len_pos - 4));
  }
#else
  (void) funcs;
  (void) n_funcs;
  /* Unsupported arch: empty .debug_frame is still valid. */
#endif

#undef FR_PUSH
#undef FR_PUSH_CIE
  *out = b;
  *relocs = R;
  *n_relocs = nR;
  return 0;
}

#if defined(MIR_H) && !MIR_NO_DBINFO
/* The source file (module source_files id, which is also the line table's
   file number) of FUNC: that of its first insn with a line, else 1. */
static uint32_t dwarf_func_file(MIR_func_t func) {
  if (func != NULL)
    for (MIR_insn_t insn = DLIST_HEAD(MIR_insn_t, func->insns); insn != NULL;
         insn = DLIST_NEXT(MIR_insn_t, insn))
      if (insn->source_line != 0 && insn->source_file_id != 0) return insn->source_file_id;
  return 1;
}

static int dwarf_header_name_p(const char *f) {
  size_t n = strlen(f);
  return n >= 2 && f[n - 2] == '.' && (f[n - 1] == 'h' || f[n - 1] == 'H');
}

/* The compile unit's name: its main source file.  Headers and "<...>"
   pseudo-files come first in source_files (a system header can be the first
   real one), so prefer a file that isn't a header, and among those the one
   where the most functions start. */
static const char *dwarf_cu_name(MIR_module_t mod) {
  uint32_t n = mod->num_source_files, best = 0, best_score = 0;
  uint32_t *funcs = calloc(n + 1, sizeof(uint32_t));
  for (MIR_item_t item = DLIST_HEAD(MIR_item_t, mod->items); item != NULL;
       item = DLIST_NEXT(MIR_item_t, item))
    if (item->item_type == MIR_func_item) {
      uint32_t f = dwarf_func_file(item->u.func);
      if (f <= n) funcs[f]++;
    }
  for (uint32_t fi = 1; fi <= n; fi++) {
    const char *f = mod->source_files[fi];
    if (f == NULL || f[0] == '<') continue;
    uint32_t score = (dwarf_header_name_p(f) ? 1 : 1u << 20) + funcs[fi];
    if (score > best_score) {
      best = fi;
      best_score = score;
    }
  }
  free(funcs);
  return best != 0 ? mod->source_files[best] : "<unknown>";
}

/* The line a function is declared on: its parameters' line when it has any,
   else FIRST_LINE (the first line of its body).  The prologue gets a line-table
   row on this line, so debuggers see where the prologue ends (the body's first
   row) and stop after it, once the arguments are in their homes. */
static uint32_t dwarf_func_decl_line(MIR_func_t func, uint32_t first_line) {
  uint32_t line = 0;
  if (func != NULL && func->dbinfo != NULL)
    for (uint32_t i = 0; i < func->dbinfo->num_vars; i++) {
      MIR_dbvar_t *v = &func->dbinfo->vars[i];
      if (v->is_param && v->decl_line != 0 && (line == 0 || v->decl_line < line)) line = v->decl_line;
    }
  if (line == 0 || (first_line != 0 && line > first_line)) line = first_line;
  return line;
}
#endif

#endif /* DWARF_GEN_H */

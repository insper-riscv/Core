/* Código na BOOT_MEMORY e na memória de instruções, dados a partir de 0x8000, assinatura em 0x9000. */
OUTPUT_ARCH("riscv")
ENTRY(_start)
SECTIONS
{
    . = 0x0;
    .text : { *(.text.init) *(.text*) }
    . = 0x8000;
    .tohost : { *(.tohost) }
    . = 0x9000;
    .sig : { *(.sig) }
    . = 0xC000;
    .expected : { *(.expected) }
}

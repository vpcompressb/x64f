 bits 64 

  global x64f
  extern LoadLibraryA
  extern GetProcAddress
section .bss

CACHE_LINE_BYTE_COUNT equ 64

BUFFER_BYTE_COUNT equ 1048576
  align CACHE_LINE_BYTE_COUNT
BUFFER:
  resb  BUFFER_BYTE_COUNT

section .data

;
; the kernel32.dll library and its procedures.
;
  align 8
WIN32_KERNEL32_NAME:
  db    "kernel32.dll",0
  align 8
WIN32_KERNEL32_HANDLE:
  dq    0
WIN32_KERNEL32_PROCEDURE_COUNT                 equ 2
WIN32_KERNEL32_PROCEDURE_NAME_BYTE_COUNT       equ 32;=1<<5 
WIN32_KERNEL32_PROCEDURE_NAME_BYTE_COUNT_SHIFT equ  5
  align WIN32_KERNEL32_PROCEDURE_NAME_BYTE_COUNT
WIN32_KERNEL32_PROCEDURE_NAME_ARRAY:
  db    "GetCommandLineA",0
  align WIN32_KERNEL32_PROCEDURE_NAME_BYTE_COUNT
  db    "CreateFileA",0
  align WIN32_KERNEL32_PROCEDURE_NAME_BYTE_COUNT
  db    "ReadFile",0
  align 8
WIN32_KERNEL32_PROCEDURE_ARRAY:
WIN32_GetCommandLineA:
  dq    0
  align 8
WIN32_CreateFileA:
  dq    0
  align 8
WIN32_ReadFile:
  dq    0

;------------------------------------------------------------------------------;

COMMAND_BYTE_COUNT  equ 8192 ; this includes the null terminator.
COMMAND_QWORD_COUNT equ COMMAND_BYTE_COUNT / 8
  align 8
COMMAND_ADDRESS:
  dq    0
  align 8
COMMAND:
  db    0 dup COMMAND_BYTE_COUNT

section .text
x64f:
  sub rsp,40
;------------------------------------------------------------------------------;
; translate non-extended ASCII-encoded text into an x86-64 binary.
; the language should double as a macro expander.

;------------------------------------------------------------------------------;
;
; load the kernel32.dll library.
;
  lea  rcx,[rel WIN32_KERNEL32_NAME]
  call LoadLibraryA
  mov  [rel WIN32_KERNEL32_HANDLE],rax
;
; load procedures of kernel32.dll into WIN32_KERNEL32_PROCEDURE_ARRAY.
;
  xor  ebx,ebx
.load_win32_kernel32_procedure:
  lea  rcx,[rel WIN32_KERNEL32_PROCEDURE_NAME_ARRAY]
  mov  rdx,rbx
  shl  rdx,WIN32_KERNEL32_PROCEDURE_NAME_BYTE_COUNT_SHIFT
  add  rdx,rcx
  mov  rcx,[rel WIN32_KERNEL32_HANDLE]
  call GetProcAddress
  lea  rcx,[rel WIN32_KERNEL32_PROCEDURE_ARRAY]
  mov  [rcx+rbx*8],rax
  inc  ebx
  cmp  ebx,WIN32_KERNEL32_PROCEDURE_COUNT
  jb   .load_win32_kernel32_procedure
;------------------------------------------------------------------------------;

;------------------------------------------------------------------------------;
;
; Query the command from the system.
;
  call [rel WIN32_GetCommandLineA]
  mov  [rel COMMAND_ADDRESS],rax
;
; Copy the command into our own storage.
;
  mov rsi,rax
  lea rdi,[rel COMMAND]
  xor rcx,rcx
.copy_command:
  mov rdx,qword[rsi+8*rcx]
  mov qword[rdi+8*rcx],rdx
  inc ecx
  cmp ecx,COMMAND_QWORD_COUNT
  jbe .copy_command
;
; The COMMAND begins with the path to our executable file, so we must skip it
; to extract the desired source file path.
;
; Doing so can be done by skipping past the second quotation mark (`"`).
;
ASCII_QUOTE_VALUE        equ 0x22
ASCII_QUOTE_VALUE_MASK64 equ 0x2222222222222222
ASCII_SPACE_VALUE        equ 0x20
  lea rsi,[rel COMMAND]
  mov byte[rsi],0x00 ; Clear the initial quote.
.find_command:
;
; Given an 8-byte pack of ASCII-encoded bytes (rbx), the result is as follows:
; The H-bit of each byte of the 8-byte pack indicates whether the corresponding
; byte equals ASCII_QUOTE_VALUE (rcx).
;
; Re: Alan Mycroft (https://www.azillionmonkeys.com/qed/asmexample.html).
;
;   HASZERO32(a  ) = (a - 0x01010101) & (~a & 0x80808080)
;   HASBYTE32(a,b) = HASZERO(a ^ (0x01010101 * b))
;
; TODO BUG: Consider escaped quotation marks (i.e., `\"`).
  ; Load an 8-byte pack of bytes.
  mov  rdx,[rsi]
  ; Make each copy of ASCII_QUOTE_VALUE into 0x00.
  mov  rax,rdx
  mov  r8 ,ASCII_QUOTE_VALUE_MASK64
  xor  rax,r8
  ; Then check which bytes are 0x00.
  mov  rbx,rax
  ; rax - 0x0101010101010101
  mov  r8 ,0x0101010101010101
  sub  rax,r8
  ; !rbx & 0x80808080800808080
  not  rbx
  mov  r9 ,0x8080808080808080
  and  rbx,r9
  ; rax = rax & rbx
  and  rax,rbx
;
; Check which bytes are 0x00 and either break or continue the loop accordingly.
;
  test rax,rax
  jnz  .find_command_end
  add  rsi,8
  jmp  .find_command
.find_command_end:
  ; Undo the clear of the initial quote.
  mov byte [rel COMMAND],ASCII_QUOTE_VALUE
;
; Now, we want to skip the quote, and if it follows with a space, skip the
; space too.
;
  ; First index which byte was the quote.
  bsf  rcx,rax
  ; Convert the index into a 1-based index from a 0-based index.
  inc  cl
  ; Extract the next byte to check if it is a space.
  shr  rdx,cl
  cmp  dl ,ASCII_SPACE_VALUE
  sete dl
  ; Translate the index into bit-strides.
  shr  rcx,3
  ; Skip the space if it exists.
  add  cl ,dl
  ; Finally, do the actual skip by advancing the command pointer.
  add  rsi,rcx
;
; At this point, rsi should now be a pointer to the source file path.
; CreateFileA ignores trailing whitespace.
;
  push 0              ; hTemplateFile
  push 0x80           ; dwdFlagsAndAttributes
  push 3              ; dwCreationDisposition
  mov  r9 ,0          ; lpSecurityAttributes
  mov  r8 ,0          ; dwSharedMode
  mov  rdx,0xC0000000 ; dwDesiredAccess
  mov  rcx,rsi        ; lpFileName
  call [rel WIN32_CreateFileA]
  ; rax : return value
;------------------------------------------------------------------------------;

  add rsp,40 
  ret


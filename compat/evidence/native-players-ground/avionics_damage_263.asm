01101d40: 41 57                            push r15
01101d42: 41 56                            push r14
01101d44: 41 55                            push r13
01101d46: 41 54                            push r12
01101d48: 56                               push rsi
01101d49: 57                               push rdi
01101d4a: 55                               push rbp
01101d4b: 53                               push rbx
01101d4c: 48 81 ec 88 00 00 00             sub rsp, 0x88
01101d53: 0f 29 74 24 70                   movaps xmmword ptr [rsp + 0x70], xmm6
01101d58: 48 89 ce                         mov rsi, rcx
01101d5b: 83 fa 0c                         cmp edx, 0xc
01101d5e: 0f 87 d8 09 00 00                ja 0x110273c
01101d64: 89 d0                            mov eax, edx
01101d66: 48 8d 0d 9f dd 15 06             lea rcx, [rip + 0x615dd9f]
01101d6d: 48 63 04 81                      movsxd rax, dword ptr [rcx + rax*4]
01101d71: 48 01 c8                         add rax, rcx
01101d74: ff e0                            jmp rax
01101d76: 48 8b 46 08                      mov rax, qword ptr [rsi + 8]
01101d7a: 8b 88 94 00 00 00                mov ecx, dword ptr [rax + 0x94]
01101d80: f7 d1                            not ecx
01101d82: f7 c1 01 80 00 00                test ecx, 0x8001
01101d88: 0f 85 ae 09 00 00                jne 0x110273c
01101d8e: c7 44 24 30 00 00 00 00          mov dword ptr [rsp + 0x30], 0
01101d96: 48 8b 88 a0 32 00 00             mov rcx, qword ptr [rax + 0x32a0]
01101d9d: 44 8b 88 48 39 00 00             mov r9d, dword ptr [rax + 0x3948]
01101da4: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
01101da9: 89 d7                            mov edi, edx
01101dab: ba 21 00 00 00                   mov edx, 0x21
01101db0: e8 bb 2c ee 01                   call 0x2fe4a70
01101db5: e9 80 09 00 00                   jmp 0x110273a
01101dba: 48 8b 5e 08                      mov rbx, qword ptr [rsi + 8]
01101dbe: 8b 83 90 00 00 00                mov eax, dword ptr [rbx + 0x90]
01101dc4: a9 00 01 00 00                   test eax, 0x100
01101dc9: 0f 84 6d 09 00 00                je 0x110273c
01101dcf: 8b 05 43 b6 04 07                mov eax, dword ptr [rip + 0x704b643]
01101dd5: ff c8                            dec eax
01101dd7: 83 f8 01                         cmp eax, 1
01101dda: 77 0a                            ja 0x1101de6
01101ddc: c7 05 32 b6 04 07 00 00 00 00    mov dword ptr [rip + 0x704b632], 0
01101de6: c7 44 24 30 ff ff ff ff          mov dword ptr [rsp + 0x30], 0xffffffff
01101dee: 83 bb e0 08 00 00 ff             cmp dword ptr [rbx + 0x8e0], -1
01101df5: 74 26                            je 0x1101e1d
01101df7: 48 8d 8b c0 08 00 00             lea rcx, [rbx + 0x8c0]
01101dfe: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
01101e03: 89 d7                            mov edi, edx
01101e05: 48 89 da                         mov rdx, rbx
01101e08: e8 e3 dd e4 01                   call 0x2f4fbf0
01101e0d: 89 fa                            mov edx, edi
01101e0f: 8b 44 24 30                      mov eax, dword ptr [rsp + 0x30]
01101e13: 89 83 e0 08 00 00                mov dword ptr [rbx + 0x8e0], eax
01101e19: 48 8b 5e 08                      mov rbx, qword ptr [rsi + 8]
01101e1d: bf 12 01 00 00                   mov edi, 0x112
01101e22: 83 bb e8 08 00 00 00             cmp dword ptr [rbx + 0x8e8], 0
01101e29: 0f 89 92 08 00 00                jns 0x11026c1
01101e2f: e9 08 09 00 00                   jmp 0x110273c
01101e34: 48 8b 05 7d 6b f4 06             mov rax, qword ptr [rip + 0x6f46b7d]
01101e3b: 48 8b 0d 9e d2 f1 06             mov rcx, qword ptr [rip + 0x6f1d29e]
01101e42: 48 85 c9                         test rcx, rcx
01101e45: 0f 84 fe 04 00 00                je 0x1102349
01101e4b: 80 3d 69 1a f3 06 00             cmp byte ptr [rip + 0x6f31a69], 0
01101e52: 0f 85 f1 04 00 00                jne 0x1102349
01101e58: 80 3d 5d 1a f3 06 00             cmp byte ptr [rip + 0x6f31a5d], 0
01101e5f: 0f 85 e4 04 00 00                jne 0x1102349
01101e65: 48 83 c1 70                      add rcx, 0x70
01101e69: 48 89 c8                         mov rax, rcx
01101e6c: e9 90 05 00 00                   jmp 0x1102401
01101e71: 48 8b 46 08                      mov rax, qword ptr [rsi + 8]
01101e75: 8b 88 94 00 00 00                mov ecx, dword ptr [rax + 0x94]
01101e7b: f7 d1                            not ecx
01101e7d: f7 c1 01 80 00 00                test ecx, 0x8001
01101e83: 0f 85 b3 08 00 00                jne 0x110273c
01101e89: 48 8b 80 18 32 00 00             mov rax, qword ptr [rax + 0x3218]
01101e90: 48 85 c0                         test rax, rax
01101e93: 0f 84 a3 08 00 00                je 0x110273c
01101e99: bf 13 01 00 00                   mov edi, 0x113
01101e9e: 83 b8 18 57 00 00 00             cmp dword ptr [rax + 0x5718], 0
01101ea5: 0f 85 16 08 00 00                jne 0x11026c1
01101eab: e9 8c 08 00 00                   jmp 0x110273c
01101eb0: 48 8b 46 08                      mov rax, qword ptr [rsi + 8]
01101eb4: 44 8b 88 88 13 00 00             mov r9d, dword ptr [rax + 0x1388]
01101ebb: 45 85 c9                         test r9d, r9d
01101ebe: 0f 84 78 08 00 00                je 0x110273c
01101ec4: 41 83 f9 10                      cmp r9d, 0x10
01101ec8: 41 b8 10 00 00 00                mov r8d, 0x10
01101ece: 45 0f 42 c1                      cmovb r8d, r9d
01101ed2: 48 8b 88 78 13 00 00             mov rcx, qword ptr [rax + 0x1378]
01101ed9: 44 89 c0                         mov eax, r8d
01101edc: 83 e0 07                         and eax, 7
01101edf: 41 83 f9 08                      cmp r9d, 8
01101ee3: 0f 83 4b 07 00 00                jae 0x1102634
01101ee9: 45 31 c9                         xor r9d, r9d
01101eec: e9 a7 07 00 00                   jmp 0x1102698
01101ef1: 48 8b 7e 08                      mov rdi, qword ptr [rsi + 8]
01101ef5: 8b 05 8d ba f4 06                mov eax, dword ptr [rip + 0x6f4ba8d]
01101efb: 8b 0d c3 96 ee 06                mov ecx, dword ptr [rip + 0x6ee96c3]
01101f01: 65 4c 8b 04 25 58 00 00 00       mov r8, qword ptr gs:[0x58]
01101f0a: 49 8b 0c c8                      mov rcx, qword ptr [r8 + rcx*8]
01101f0e: 3b 81 04 00 00 00                cmp eax, dword ptr [rcx + 4]
01101f14: 0f 8f 48 08 00 00                jg 0x1102762
01101f1a: 48 8b 8f 98 0f 00 00             mov rcx, qword ptr [rdi + 0xf98]
01101f21: 48 8d 05 10 ba f4 06             lea rax, [rip + 0x6f4ba10]
01101f28: 48 85 c9                         test rcx, rcx
01101f2b: 74 1f                            je 0x1101f4c
01101f2d: 44 8b 87 78 01 00 00             mov r8d, dword ptr [rdi + 0x178]
01101f34: 44 39 81 f0 02 00 00             cmp dword ptr [rcx + 0x2f0], r8d
01101f3b: 76 0f                            jbe 0x1101f4c
01101f3d: 4b 8d 04 80                      lea rax, [r8 + r8*4]
01101f41: 48 c1 e0 04                      shl rax, 4
01101f45: 48 03 81 e0 02 00 00             add rax, qword ptr [rcx + 0x2e0]
01101f4c: 48 8b 0d 65 6a f4 06             mov rcx, qword ptr [rip + 0x6f46a65]
01101f53: 48 8b 89 00 04 00 00             mov rcx, qword ptr [rcx + 0x400]
01101f5a: 44 8b 81 84 04 00 00             mov r8d, dword ptr [rcx + 0x484]
01101f61: bf 09 01 00 00                   mov edi, 0x109
01101f66: 44 3b 81 f0 02 00 00             cmp r8d, dword ptr [rcx + 0x2f0]
01101f6d: 0f 83 4e 07 00 00                jae 0x11026c1
01101f73: 4c 8b 89 e0 02 00 00             mov r9, qword ptr [rcx + 0x2e0]
01101f7a: 4f 8b 04 c1                      mov r8, qword ptr [r9 + r8*8]
01101f7e: 4d 85 c0                         test r8, r8
01101f81: 0f 84 3a 07 00 00                je 0x11026c1
01101f87: 41 83 78 44 05                   cmp dword ptr [r8 + 0x44], 5
01101f8c: 0f 85 2f 07 00 00                jne 0x11026c1
01101f92: 83 78 40 01                      cmp dword ptr [rax + 0x40], 1
01101f96: 0f 85 25 07 00 00                jne 0x11026c1
01101f9c: 48 81 c1 28 0b 00 00             add rcx, 0xb28
01101fa3: 89 d3                            mov ebx, edx
01101fa5: ba 01 00 00 00                   mov edx, 1
01101faa: 41 b0 01                         mov r8b, 1
01101fad: e8 ae e6 63 00                   call 0x1740660
01101fb2: 89 da                            mov edx, ebx
01101fb4: e9 08 07 00 00                   jmp 0x11026c1
01101fb9: 4c 8b 76 08                      mov r14, qword ptr [rsi + 8]
01101fbd: 48 8b 05 f4 69 f4 06             mov rax, qword ptr [rip + 0x6f469f4]
01101fc4: 48 8b 0d 15 d1 f1 06             mov rcx, qword ptr [rip + 0x6f1d115]
01101fcb: 48 85 c9                         test rcx, rcx
01101fce: 0f 84 a1 03 00 00                je 0x1102375
01101fd4: 80 3d e0 18 f3 06 00             cmp byte ptr [rip + 0x6f318e0], 0
01101fdb: 0f 85 94 03 00 00                jne 0x1102375
01101fe1: 80 3d d4 18 f3 06 00             cmp byte ptr [rip + 0x6f318d4], 0
01101fe8: 0f 85 87 03 00 00                jne 0x1102375
01101fee: 89 d5                            mov ebp, edx
01101ff0: 48 83 c1 70                      add rcx, 0x70
01101ff4: 48 89 c8                         mov rax, rcx
01101ff7: e9 96 04 00 00                   jmp 0x1102492
01101ffc: 48 8b 7e 08                      mov rdi, qword ptr [rsi + 8]
01102000: 8b 05 82 b9 f4 06                mov eax, dword ptr [rip + 0x6f4b982]
01102006: 8b 0d b8 95 ee 06                mov ecx, dword ptr [rip + 0x6ee95b8]
0110200c: 65 4c 8b 04 25 58 00 00 00       mov r8, qword ptr gs:[0x58]
01102015: 49 8b 0c c8                      mov rcx, qword ptr [r8 + rcx*8]
01102019: 3b 81 04 00 00 00                cmp eax, dword ptr [rcx + 4]
0110201f: 0f 8f db 07 00 00                jg 0x1102800
01102025: 48 8b 8f 98 0f 00 00             mov rcx, qword ptr [rdi + 0xf98]
0110202c: 48 8d 05 05 b9 f4 06             lea rax, [rip + 0x6f4b905]
01102033: 48 85 c9                         test rcx, rcx
01102036: 74 1f                            je 0x1102057
01102038: 44 8b 87 78 01 00 00             mov r8d, dword ptr [rdi + 0x178]
0110203f: 44 39 81 f0 02 00 00             cmp dword ptr [rcx + 0x2f0], r8d
01102046: 76 0f                            jbe 0x1102057
01102048: 4b 8d 04 80                      lea rax, [r8 + r8*4]
0110204c: 48 c1 e0 04                      shl rax, 4
01102050: 48 03 81 e0 02 00 00             add rax, qword ptr [rcx + 0x2e0]
01102057: 48 8b 0d 5a 69 f4 06             mov rcx, qword ptr [rip + 0x6f4695a]
0110205e: 48 8b 89 00 04 00 00             mov rcx, qword ptr [rcx + 0x400]
01102065: 44 8b 81 84 04 00 00             mov r8d, dword ptr [rcx + 0x484]
0110206c: 44 3b 81 f0 02 00 00             cmp r8d, dword ptr [rcx + 0x2f0]
01102073: 73 35                            jae 0x11020aa
01102075: 4c 8b 89 e0 02 00 00             mov r9, qword ptr [rcx + 0x2e0]
0110207c: 4f 8b 04 c1                      mov r8, qword ptr [r9 + r8*8]
01102080: 4d 85 c0                         test r8, r8
01102083: 74 25                            je 0x11020aa
01102085: 41 83 78 44 05                   cmp dword ptr [r8 + 0x44], 5
0110208a: 75 1e                            jne 0x11020aa
0110208c: 83 78 40 00                      cmp dword ptr [rax + 0x40], 0
01102090: 75 18                            jne 0x11020aa
01102092: 48 81 c1 28 0b 00 00             add rcx, 0xb28
01102099: 89 d7                            mov edi, edx
0110209b: ba 01 00 00 00                   mov edx, 1
011020a0: 41 b0 01                         mov r8b, 1
011020a3: e8 b8 e5 63 00                   call 0x1740660
011020a8: 89 fa                            mov edx, edi
011020aa: 48 8b 46 08                      mov rax, qword ptr [rsi + 8]
011020ae: 8b 88 94 00 00 00                mov ecx, dword ptr [rax + 0x94]
011020b4: f7 d1                            not ecx
011020b6: f7 c1 01 80 00 00                test ecx, 0x8001
011020bc: 0f 85 7a 06 00 00                jne 0x110273c
011020c2: 48 8b 80 18 4a 00 00             mov rax, qword ptr [rax + 0x4a18]
011020c9: bf 0e 01 00 00                   mov edi, 0x10e
011020ce: 80 b8 65 04 00 00 00             cmp byte ptr [rax + 0x465], 0
011020d5: 0f 84 61 06 00 00                je 0x110273c
011020db: e9 e1 05 00 00                   jmp 0x11026c1
011020e0: 48 8b 5e 08                      mov rbx, qword ptr [rsi + 8]
011020e4: 8b 83 94 00 00 00                mov eax, dword ptr [rbx + 0x94]
011020ea: f7 d0                            not eax
011020ec: a9 01 80 00 00                   test eax, 0x8001
011020f1: 0f 85 45 06 00 00                jne 0x110273c
011020f7: 89 d7                            mov edi, edx
011020f9: c7 44 24 2c 00 00 00 00          mov dword ptr [rsp + 0x2c], 0
01102101: 48 8b 8b a0 32 00 00             mov rcx, qword ptr [rbx + 0x32a0]
01102108: 44 8b 8b 48 39 00 00             mov r9d, dword ptr [rbx + 0x3948]
0110210f: 4c 8d 44 24 2c                   lea r8, [rsp + 0x2c]
01102114: ba 22 00 00 00                   mov edx, 0x22
01102119: e8 52 29 ee 01                   call 0x2fe4a70
0110211e: 48 8b 9b 38 10 00 00             mov rbx, qword ptr [rbx + 0x1038]
01102125: 48 85 db                         test rbx, rbx
01102128: 0f 84 0c 06 00 00                je 0x110273a
0110212e: 8b 83 90 13 00 00                mov eax, dword ptr [rbx + 0x1390]
01102134: 48 85 c0                         test rax, rax
01102137: 0f 84 fd 05 00 00                je 0x110273a
0110213d: 4c 8b b3 88 13 00 00             mov r14, qword ptr [rbx + 0x1388]
01102144: 4c 6b f8 58                      imul r15, rax, 0x58
01102148: 48 8b 83 78 02 00 00             mov rax, qword ptr [rbx + 0x278]
0110214f: 66 83 b8 8c 00 00 00 00          cmp word ptr [rax + 0x8c], 0
01102157: 0f 84 82 05 00 00                je 0x11026df
0110215d: 0f 57 f6                         xorps xmm6, xmm6
01102160: 41 bc 98 13 00 00                mov r12d, 0x1398
01102166: 4c 8d 6c 24 30                   lea r13, [rsp + 0x30]
0110216b: 31 ed                            xor ebp, ebp
0110216d: eb 0e                            jmp 0x110217d
0110216f: 90                               nop 
01102170: 48 83 c5 58                      add rbp, 0x58
01102174: 49 39 ef                         cmp r15, rbp
01102177: 0f 84 bd 05 00 00                je 0x110273a
0110217d: 49 8b 0c 2e                      mov rcx, qword ptr [r14 + rbp]
01102181: 48 85 c9                         test rcx, rcx
01102184: 74 ea                            je 0x1102170
01102186: 0f 29 74 24 50                   movaps xmmword ptr [rsp + 0x50], xmm6
0110218b: 0f 29 74 24 40                   movaps xmmword ptr [rsp + 0x40], xmm6
01102190: 0f 29 74 24 30                   movaps xmmword ptr [rsp + 0x30], xmm6
01102195: 48 c7 44 24 60 00 00 00 00       mov qword ptr [rsp + 0x60], 0
0110219e: 45 8b 4c 2e 0c                   mov r9d, dword ptr [r14 + rbp + 0xc]
011021a3: 4c 8b 83 78 02 00 00             mov r8, qword ptr [rbx + 0x278]
011021aa: 4d 01 e0                         add r8, r12
011021ad: 48 8b 01                         mov rax, qword ptr [rcx]
011021b0: 4c 89 6c 24 20                   mov qword ptr [rsp + 0x20], r13
011021b5: 31 d2                            xor edx, edx
011021b7: ff 50 20                         call qword ptr [rax + 0x20]
011021ba: eb b4                            jmp 0x1102170
011021bc: 48 8b 05 f5 67 f4 06             mov rax, qword ptr [rip + 0x6f467f5]
011021c3: 48 8b 0d 16 cf f1 06             mov rcx, qword ptr [rip + 0x6f1cf16]
011021ca: 48 85 c9                         test rcx, rcx
011021cd: 0f 84 d0 01 00 00                je 0x11023a3
011021d3: 80 3d e1 16 f3 06 00             cmp byte ptr [rip + 0x6f316e1], 0
011021da: 0f 85 c3 01 00 00                jne 0x11023a3
011021e0: 80 3d d5 16 f3 06 00             cmp byte ptr [rip + 0x6f316d5], 0
011021e7: 0f 85 b6 01 00 00                jne 0x11023a3
011021ed: 48 83 c1 70                      add rcx, 0x70
011021f1: 48 89 c8                         mov rax, rcx
011021f4: e9 09 03 00 00                   jmp 0x1102502
011021f9: 48 8b 05 b8 67 f4 06             mov rax, qword ptr [rip + 0x6f467b8]
01102200: 48 8b 0d d9 ce f1 06             mov rcx, qword ptr [rip + 0x6f1ced9]
01102207: 48 85 c9                         test rcx, rcx
0110220a: 0f 84 bf 01 00 00                je 0x11023cf
01102210: 80 3d a4 16 f3 06 00             cmp byte ptr [rip + 0x6f316a4], 0
01102217: 0f 85 b2 01 00 00                jne 0x11023cf
0110221d: 80 3d 98 16 f3 06 00             cmp byte ptr [rip + 0x6f31698], 0
01102224: 0f 85 a5 01 00 00                jne 0x11023cf
0110222a: 48 83 c1 70                      add rcx, 0x70
0110222e: 48 89 c8                         mov rax, rcx
01102231: e9 5b 03 00 00                   jmp 0x1102591
01102236: 48 8b 46 08                      mov rax, qword ptr [rsi + 8]
0110223a: 8b 88 94 00 00 00                mov ecx, dword ptr [rax + 0x94]
01102240: f7 d1                            not ecx
01102242: f7 c1 01 80 00 00                test ecx, 0x8001
01102248: 0f 85 ee 04 00 00                jne 0x110273c
0110224e: 48 8b 80 18 4a 00 00             mov rax, qword ptr [rax + 0x4a18]
01102255: bf 11 01 00 00                   mov edi, 0x111
0110225a: 80 b8 6f 04 00 00 00             cmp byte ptr [rax + 0x46f], 0
01102261: 0f 84 d5 04 00 00                je 0x110273c
01102267: e9 55 04 00 00                   jmp 0x11026c1
0110226c: 48 8b 7e 08                      mov rdi, qword ptr [rsi + 8]
01102270: 8b 05 12 b7 f4 06                mov eax, dword ptr [rip + 0x6f4b712]
01102276: 8b 0d 48 93 ee 06                mov ecx, dword ptr [rip + 0x6ee9348]
0110227c: 65 4c 8b 04 25 58 00 00 00       mov r8, qword ptr gs:[0x58]
01102285: 49 8b 0c c8                      mov rcx, qword ptr [r8 + rcx*8]
01102289: 3b 81 04 00 00 00                cmp eax, dword ptr [rcx + 4]
0110228f: 0f 8f 09 06 00 00                jg 0x110289e
01102295: 48 8b 8f 98 0f 00 00             mov rcx, qword ptr [rdi + 0xf98]
0110229c: 48 8d 05 95 b6 f4 06             lea rax, [rip + 0x6f4b695]
011022a3: 48 85 c9                         test rcx, rcx
011022a6: 74 1f                            je 0x11022c7
011022a8: 44 8b 87 78 01 00 00             mov r8d, dword ptr [rdi + 0x178]
011022af: 44 39 81 f0 02 00 00             cmp dword ptr [rcx + 0x2f0], r8d
011022b6: 76 0f                            jbe 0x11022c7
011022b8: 4b 8d 04 80                      lea rax, [r8 + r8*4]
011022bc: 48 c1 e0 04                      shl rax, 4
011022c0: 48 03 81 e0 02 00 00             add rax, qword ptr [rcx + 0x2e0]
011022c7: 48 8b 0d ea 66 f4 06             mov rcx, qword ptr [rip + 0x6f466ea]
011022ce: 48 8b 89 00 04 00 00             mov rcx, qword ptr [rcx + 0x400]
011022d5: 44 8b 81 84 04 00 00             mov r8d, dword ptr [rcx + 0x484]
011022dc: 44 3b 81 f0 02 00 00             cmp r8d, dword ptr [rcx + 0x2f0]
011022e3: 73 35                            jae 0x110231a
011022e5: 4c 8b 89 e0 02 00 00             mov r9, qword ptr [rcx + 0x2e0]
011022ec: 4f 8b 04 c1                      mov r8, qword ptr [r9 + r8*8]
011022f0: 4d 85 c0                         test r8, r8
011022f3: 74 25                            je 0x110231a
011022f5: 41 83 78 44 05                   cmp dword ptr [r8 + 0x44], 5
011022fa: 75 1e                            jne 0x110231a
011022fc: 83 78 40 03                      cmp dword ptr [rax + 0x40], 3
01102300: 75 18                            jne 0x110231a
01102302: 48 81 c1 28 0b 00 00             add rcx, 0xb28
01102309: 89 d7                            mov edi, edx
0110230b: ba 01 00 00 00                   mov edx, 1
01102310: 41 b0 01                         mov r8b, 1
01102313: e8 48 e3 63 00                   call 0x1740660
01102318: 89 fa                            mov edx, edi
0110231a: 48 8b 46 08                      mov rax, qword ptr [rsi + 8]
0110231e: 8b 88 94 00 00 00                mov ecx, dword ptr [rax + 0x94]
01102324: f7 d1                            not ecx
01102326: f7 c1 01 80 00 00                test ecx, 0x8001
0110232c: 0f 85 0a 04 00 00                jne 0x110273c
01102332: bf 0f 01 00 00                   mov edi, 0x10f
01102337: 80 b8 28 30 00 00 00             cmp byte ptr [rax + 0x3028], 0
0110233e: 0f 84 f8 03 00 00                je 0x110273c
01102344: e9 78 03 00 00                   jmp 0x11026c1
01102349: 48 8b 88 10 04 00 00             mov rcx, qword ptr [rax + 0x410]
01102350: 48 85 c9                         test rcx, rcx
01102353: 0f 84 a2 00 00 00                je 0x11023fb
01102359: 80 b9 e9 05 00 00 01             cmp byte ptr [rcx + 0x5e9], 1
01102360: 0f 85 95 00 00 00                jne 0x11023fb
01102366: 48 81 c1 38 06 00 00             add rcx, 0x638
0110236d: 48 89 c8                         mov rax, rcx
01102370: e9 8c 00 00 00                   jmp 0x1102401
01102375: 48 8b 88 10 04 00 00             mov rcx, qword ptr [rax + 0x410]
0110237c: 48 85 c9                         test rcx, rcx
0110237f: 0f 84 05 01 00 00                je 0x110248a
01102385: 80 b9 e9 05 00 00 01             cmp byte ptr [rcx + 0x5e9], 1
0110238c: 0f 85 f8 00 00 00                jne 0x110248a
01102392: 89 d5                            mov ebp, edx
01102394: 48 81 c1 38 06 00 00             add rcx, 0x638
0110239b: 48 89 c8                         mov rax, rcx
0110239e: e9 ef 00 00 00                   jmp 0x1102492
011023a3: 48 8b 88 10 04 00 00             mov rcx, qword ptr [rax + 0x410]
011023aa: 48 85 c9                         test rcx, rcx
011023ad: 0f 84 49 01 00 00                je 0x11024fc
011023b3: 80 b9 e9 05 00 00 01             cmp byte ptr [rcx + 0x5e9], 1
011023ba: 0f 85 3c 01 00 00                jne 0x11024fc
011023c0: 48 81 c1 38 06 00 00             add rcx, 0x638
011023c7: 48 89 c8                         mov rax, rcx
011023ca: e9 33 01 00 00                   jmp 0x1102502
011023cf: 48 8b 88 10 04 00 00             mov rcx, qword ptr [rax + 0x410]
011023d6: 48 85 c9                         test rcx, rcx
011023d9: 0f 84 ac 01 00 00                je 0x110258b
011023df: 80 b9 e9 05 00 00 01             cmp byte ptr [rcx + 0x5e9], 1
011023e6: 0f 85 9f 01 00 00                jne 0x110258b
011023ec: 48 81 c1 38 06 00 00             add rcx, 0x638
011023f3: 48 89 c8                         mov rax, rcx
011023f6: e9 96 01 00 00                   jmp 0x1102591
011023fb: 48 05 e0 02 00 00                add rax, 0x2e0
01102401: 48 8b 4e 08                      mov rcx, qword ptr [rsi + 8]
01102405: 44 8b b9 10 11 00 00             mov r15d, dword ptr [rcx + 0x1110]
0110240c: 4d 85 ff                         test r15, r15
0110240f: 0f 84 27 03 00 00                je 0x110273c
01102415: 89 d3                            mov ebx, edx
01102417: f2 0f 10 00                      movsd xmm0, qword ptr [rax]
0110241b: 0f 57 f6                         xorps xmm6, xmm6
0110241e: f2 0f 5a f0                      cvtsd2ss xmm6, xmm0
01102422: 49 c1 e7 03                      shl r15, 3
01102426: 4c 8b a1 08 11 00 00             mov r12, qword ptr [rcx + 0x1108]
0110242d: bf ff ff ff ff                   mov edi, 0xffffffff
01102432: 45 31 ed                         xor r13d, r13d
01102435: eb 16                            jmp 0x110244d
01102437: 66 0f 1f 84 00 00 00 00 00       nop word ptr [rax + rax]
01102440: 49 83 c5 08                      add r13, 8
01102444: 4d 39 ef                         cmp r15, r13
01102447: 0f 84 cc 01 00 00                je 0x1102619
0110244d: 4f 8b 34 2c                      mov r14, qword ptr [r12 + r13]
01102451: 49 8b 06                         mov rax, qword ptr [r14]
01102454: 4c 89 f1                         mov rcx, r14
01102457: ff 50 08                         call qword ptr [rax + 8]
0110245a: 85 c0                            test eax, eax
0110245c: 75 e2                            jne 0x1102440
0110245e: 48 8b 56 08                      mov rdx, qword ptr [rsi + 8]
01102462: f3 0f 10 9a 88 11 00 00          movss xmm3, dword ptr [rdx + 0x1188]
0110246a: 48 81 c2 e0 15 00 00             add rdx, 0x15e0
01102471: 49 8b 06                         mov rax, qword ptr [r14]
01102474: f3 0f 11 74 24 20                movss dword ptr [rsp + 0x20], xmm6
0110247a: 4c 89 f1                         mov rcx, r14
0110247d: 41 b0 01                         mov r8b, 1
01102480: ff 50 60                         call qword ptr [rax + 0x60]
01102483: bf 0b 01 00 00                   mov edi, 0x10b
01102488: eb b6                            jmp 0x1102440
0110248a: 89 d5                            mov ebp, edx
0110248c: 48 05 e0 02 00 00                add rax, 0x2e0
01102492: bf 0a 01 00 00                   mov edi, 0x10a
01102497: 41 83 be 10 11 00 00 00          cmp dword ptr [r14 + 0x1110], 0
0110249f: 74 54                            je 0x11024f5
011024a1: f2 0f 10 00                      movsd xmm0, qword ptr [rax]
011024a5: 0f 57 f6                         xorps xmm6, xmm6
011024a8: f2 0f 5a f0                      cvtsd2ss xmm6, xmm0
011024ac: 49 8d 9e e0 15 00 00             lea rbx, [r14 + 0x15e0]
011024b3: 45 31 ff                         xor r15d, r15d
011024b6: 66 2e 0f 1f 84 00 00 00 00 00    nop word ptr cs:[rax + rax]
011024c0: 49 8b 86 08 11 00 00             mov rax, qword ptr [r14 + 0x1108]
011024c7: 4a 8b 0c f8                      mov rcx, qword ptr [rax + r15*8]
011024cb: f3 41 0f 10 9e 88 11 00 00       movss xmm3, dword ptr [r14 + 0x1188]
011024d4: 48 8b 01                         mov rax, qword ptr [rcx]
011024d7: f3 0f 11 74 24 20                movss dword ptr [rsp + 0x20], xmm6
011024dd: 48 89 da                         mov rdx, rbx
011024e0: 41 b0 01                         mov r8b, 1
011024e3: ff 50 60                         call qword ptr [rax + 0x60]
011024e6: 49 ff c7                         inc r15
011024e9: 41 8b 86 10 11 00 00             mov eax, dword ptr [r14 + 0x1110]
011024f0: 49 39 c7                         cmp r15, rax
011024f3: 72 cb                            jb 0x11024c0
011024f5: 89 ea                            mov edx, ebp
011024f7: e9 c5 01 00 00                   jmp 0x11026c1
011024fc: 48 05 e0 02 00 00                add rax, 0x2e0
01102502: 48 8b 4e 08                      mov rcx, qword ptr [rsi + 8]
01102506: 44 8b b9 10 11 00 00             mov r15d, dword ptr [rcx + 0x1110]
0110250d: 4d 85 ff                         test r15, r15
01102510: 0f 84 26 02 00 00                je 0x110273c
01102516: 89 d3                            mov ebx, edx
01102518: f2 0f 10 00                      movsd xmm0, qword ptr [rax]
0110251c: 0f 57 f6                         xorps xmm6, xmm6
0110251f: f2 0f 5a f0                      cvtsd2ss xmm6, xmm0
01102523: 49 c1 e7 03                      shl r15, 3
01102527: 4c 8b a1 08 11 00 00             mov r12, qword ptr [rcx + 0x1108]
0110252e: bf ff ff ff ff                   mov edi, 0xffffffff
01102533: 45 31 ed                         xor r13d, r13d
01102536: eb 15                            jmp 0x110254d
01102538: 0f 1f 84 00 00 00 00 00          nop dword ptr [rax + rax]
01102540: 49 83 c5 08                      add r13, 8
01102544: 4d 39 ef                         cmp r15, r13
01102547: 0f 84 cc 00 00 00                je 0x1102619
0110254d: 4f 8b 34 2c                      mov r14, qword ptr [r12 + r13]
01102551: 49 8b 06                         mov rax, qword ptr [r14]
01102554: 4c 89 f1                         mov rcx, r14
01102557: ff 50 08                         call qword ptr [rax + 8]
0110255a: 83 f8 01                         cmp eax, 1
0110255d: 75 e1                            jne 0x1102540
0110255f: 48 8b 56 08                      mov rdx, qword ptr [rsi + 8]
01102563: f3 0f 10 9a 88 11 00 00          movss xmm3, dword ptr [rdx + 0x1188]
0110256b: 48 81 c2 e0 15 00 00             add rdx, 0x15e0
01102572: 49 8b 06                         mov rax, qword ptr [r14]
01102575: f3 0f 11 74 24 20                movss dword ptr [rsp + 0x20], xmm6
0110257b: 4c 89 f1                         mov rcx, r14
0110257e: 41 b0 01                         mov r8b, 1
01102581: ff 50 60                         call qword ptr [rax + 0x60]
01102584: bf 0c 01 00 00                   mov edi, 0x10c
01102589: eb b5                            jmp 0x1102540
0110258b: 48 05 e0 02 00 00                add rax, 0x2e0
01102591: 48 8b 4e 08                      mov rcx, qword ptr [rsi + 8]
01102595: 44 8b b9 10 11 00 00             mov r15d, dword ptr [rcx + 0x1110]
0110259c: 4d 85 ff                         test r15, r15
0110259f: 0f 84 97 01 00 00                je 0x110273c
011025a5: 89 d3                            mov ebx, edx
011025a7: f2 0f 10 00                      movsd xmm0, qword ptr [rax]
011025ab: 0f 57 f6                         xorps xmm6, xmm6
011025ae: f2 0f 5a f0                      cvtsd2ss xmm6, xmm0
011025b2: 49 c1 e7 03                      shl r15, 3
011025b6: 4c 8b a1 08 11 00 00             mov r12, qword ptr [rcx + 0x1108]
011025bd: bf ff ff ff ff                   mov edi, 0xffffffff
011025c2: 45 31 ed                         xor r13d, r13d
011025c5: eb 12                            jmp 0x11025d9
011025c7: 66 0f 1f 84 00 00 00 00 00       nop word ptr [rax + rax]
011025d0: 49 83 c5 08                      add r13, 8
011025d4: 4d 39 ef                         cmp r15, r13
011025d7: 74 40                            je 0x1102619
011025d9: 4f 8b 34 2c                      mov r14, qword ptr [r12 + r13]
011025dd: 49 8b 06                         mov rax, qword ptr [r14]
011025e0: 4c 89 f1                         mov rcx, r14
011025e3: ff 50 08                         call qword ptr [rax + 8]
011025e6: ff c8                            dec eax
011025e8: 83 f8 02                         cmp eax, 2
011025eb: 77 e3                            ja 0x11025d0
011025ed: 48 8b 56 08                      mov rdx, qword ptr [rsi + 8]
011025f1: f3 0f 10 9a 88 11 00 00          movss xmm3, dword ptr [rdx + 0x1188]
011025f9: 48 81 c2 e0 15 00 00             add rdx, 0x15e0
01102600: 49 8b 06                         mov rax, qword ptr [r14]
01102603: f3 0f 11 74 24 20                movss dword ptr [rsp + 0x20], xmm6
01102609: 4c 89 f1                         mov rcx, r14
0110260c: 41 b0 01                         mov r8b, 1
0110260f: ff 50 60                         call qword ptr [rax + 0x60]
01102612: bf 0d 01 00 00                   mov edi, 0x10d
01102617: eb b7                            jmp 0x11025d0
01102619: b8 fe ff ff ff                   mov eax, 0xfffffffe
0110261e: 89 d9                            mov ecx, ebx
01102620: d3 c0                            rol eax, cl
01102622: 66 21 46 10                      and word ptr [rsi + 0x10], ax
01102626: 83 ff ff                         cmp edi, -1
01102629: 0f 85 9f 00 00 00                jne 0x11026ce
0110262f: e9 15 01 00 00                   jmp 0x1102749
01102634: 41 83 e0 18                      and r8d, 0x18
01102638: 45 31 c9                         xor r9d, r9d
0110263b: 0f 1f 44 00 00                   nop dword ptr [rax + rax]
01102640: 4e 8b 14 c9                      mov r10, qword ptr [rcx + r9*8]
01102644: 41 c6 42 18 01                   mov byte ptr [r10 + 0x18], 1
01102649: 4e 8b 54 c9 08                   mov r10, qword ptr [rcx + r9*8 + 8]
0110264e: 41 c6 42 18 01                   mov byte ptr [r10 + 0x18], 1
01102653: 4e 8b 54 c9 10                   mov r10, qword ptr [rcx + r9*8 + 0x10]
01102658: 41 c6 42 18 01                   mov byte ptr [r10 + 0x18], 1
0110265d: 4e 8b 54 c9 18                   mov r10, qword ptr [rcx + r9*8 + 0x18]
01102662: 41 c6 42 18 01                   mov byte ptr [r10 + 0x18], 1
01102667: 4e 8b 54 c9 20                   mov r10, qword ptr [rcx + r9*8 + 0x20]
0110266c: 41 c6 42 18 01                   mov byte ptr [r10 + 0x18], 1
01102671: 4e 8b 54 c9 28                   mov r10, qword ptr [rcx + r9*8 + 0x28]
01102676: 41 c6 42 18 01                   mov byte ptr [r10 + 0x18], 1
0110267b: 4e 8b 54 c9 30                   mov r10, qword ptr [rcx + r9*8 + 0x30]
01102680: 41 c6 42 18 01                   mov byte ptr [r10 + 0x18], 1
01102685: 4e 8b 54 c9 38                   mov r10, qword ptr [rcx + r9*8 + 0x38]
0110268a: 41 c6 42 18 01                   mov byte ptr [r10 + 0x18], 1
0110268f: 49 83 c1 08                      add r9, 8
01102693: 4d 39 c8                         cmp r8, r9
01102696: 75 a8                            jne 0x1102640
01102698: bf 0f 01 00 00                   mov edi, 0x10f
0110269d: 48 85 c0                         test rax, rax
011026a0: 74 1f                            je 0x11026c1
011026a2: 4a 8d 0c c9                      lea rcx, [rcx + r9*8]
011026a6: 45 31 c0                         xor r8d, r8d
011026a9: 0f 1f 80 00 00 00 00             nop dword ptr [rax]
011026b0: 4e 8b 0c c1                      mov r9, qword ptr [rcx + r8*8]
011026b4: 41 c6 41 18 01                   mov byte ptr [r9 + 0x18], 1
011026b9: 49 ff c0                         inc r8
011026bc: 4c 39 c0                         cmp rax, r8
011026bf: 75 ef                            jne 0x11026b0
011026c1: b8 fe ff ff ff                   mov eax, 0xfffffffe
011026c6: 89 d1                            mov ecx, edx
011026c8: d3 c0                            rol eax, cl
011026ca: 66 21 46 10                      and word ptr [rsi + 0x10], ax
011026ce: b9 04 00 00 00                   mov ecx, 4
011026d3: 89 fa                            mov edx, edi
011026d5: 41 89 f8                         mov r8d, edi
011026d8: e8 73 ae a3 00                   call 0x1b3d550
011026dd: eb 6a                            jmp 0x1102749
011026df: 0f 57 f6                         xorps xmm6, xmm6
011026e2: 41 bc 98 13 00 00                mov r12d, 0x1398
011026e8: 4c 8d 6c 24 30                   lea r13, [rsp + 0x30]
011026ed: 31 ed                            xor ebp, ebp
011026ef: eb 09                            jmp 0x11026fa
011026f1: 48 83 c5 58                      add rbp, 0x58
011026f5: 49 39 ef                         cmp r15, rbp
011026f8: 74 40                            je 0x110273a
011026fa: 49 8b 0c 2e                      mov rcx, qword ptr [r14 + rbp]
011026fe: 48 85 c9                         test rcx, rcx
01102701: 74 ee                            je 0x11026f1
01102703: 0f 29 74 24 50                   movaps xmmword ptr [rsp + 0x50], xmm6
01102708: 0f 29 74 24 40                   movaps xmmword ptr [rsp + 0x40], xmm6
0110270d: 0f 29 74 24 30                   movaps xmmword ptr [rsp + 0x30], xmm6
01102712: 48 c7 44 24 60 00 00 00 00       mov qword ptr [rsp + 0x60], 0
0110271b: 4c 8b 83 78 02 00 00             mov r8, qword ptr [rbx + 0x278]
01102722: 4d 01 e0                         add r8, r12
01102725: 48 8b 01                         mov rax, qword ptr [rcx]
01102728: 4c 89 6c 24 20                   mov qword ptr [rsp + 0x20], r13
0110272d: 31 d2                            xor edx, edx
0110272f: 41 b9 ff ff ff ff                mov r9d, 0xffffffff
01102735: ff 50 20                         call qword ptr [rax + 0x20]
01102738: eb b7                            jmp 0x11026f1
0110273a: 89 fa                            mov edx, edi
0110273c: b8 fe ff ff ff                   mov eax, 0xfffffffe
01102741: 89 d1                            mov ecx, edx
01102743: d3 c0                            rol eax, cl
01102745: 66 21 46 10                      and word ptr [rsi + 0x10], ax
01102749: 0f 28 74 24 70                   movaps xmm6, xmmword ptr [rsp + 0x70]
0110274e: 48 81 c4 88 00 00 00             add rsp, 0x88
01102755: 5b                               pop rbx
01102756: 5d                               pop rbp
01102757: 5f                               pop rdi
01102758: 5e                               pop rsi
01102759: 41 5c                            pop r12
0110275b: 41 5d                            pop r13
0110275d: 41 5e                            pop r14
0110275f: 41 5f                            pop r15
01102761: c3                               ret 
01102762: 48 8d 0d 1f b2 f4 06             lea rcx, [rip + 0x6f4b21f]
01102769: 89 d3                            mov ebx, edx
0110276b: e8 74 ad a2 05                   call 0x6b2d4e4
01102770: 89 da                            mov edx, ebx
01102772: 83 3d 0f b2 f4 06 ff             cmp dword ptr [rip + 0x6f4b20f], -1
01102779: 0f 85 9b f7 ff ff                jne 0x1101f1a
0110277f: 0f 57 c0                         xorps xmm0, xmm0
01102782: 0f 11 05 af b1 f4 06             movups xmmword ptr [rip + 0x6f4b1af], xmm0
01102789: c7 05 b5 b1 f4 06 ff ff ff ff    mov dword ptr [rip + 0x6f4b1b5], 0xffffffff
01102793: 48 c7 05 ae b1 f4 06 00 00 00 00 mov qword ptr [rip + 0x6f4b1ae], 0
0110279e: 48 c7 05 a8 b1 f4 06 00 00 00 00 mov qword ptr [rip + 0x6f4b1a8], 0
011027a9: 48 b8 00 00 80 3f 00 00 80 3f    movabs rax, 0x3f8000003f800000
011027b3: 48 89 05 a2 b1 f4 06             mov qword ptr [rip + 0x6f4b1a2], rax
011027ba: c7 05 a0 b1 f4 06 00 00 80 3f    mov dword ptr [rip + 0x6f4b1a0], 0x3f800000
011027c4: 0f 11 05 9d b1 f4 06             movups xmmword ptr [rip + 0x6f4b19d], xmm0
011027cb: c7 05 a3 b1 f4 06 00 00 00 00    mov dword ptr [rip + 0x6f4b1a3], 0
011027d5: b8 ff ff ff ff                   mov eax, 0xffffffff
011027da: 48 89 05 9b b1 f4 06             mov qword ptr [rip + 0x6f4b19b], rax
011027e1: 48 8d 0d 48 6b 05 00             lea rcx, [rip + 0x56b48]
011027e8: e8 9f 53 a2 05                   call 0x6b27b8c
011027ed: 48 8d 0d 94 b1 f4 06             lea rcx, [rip + 0x6f4b194]
011027f4: e8 67 ad a2 05                   call 0x6b2d560
011027f9: 89 da                            mov edx, ebx
011027fb: e9 1a f7 ff ff                   jmp 0x1101f1a
01102800: 48 8d 0d 81 b1 f4 06             lea rcx, [rip + 0x6f4b181]
01102807: 89 d3                            mov ebx, edx
01102809: e8 d6 ac a2 05                   call 0x6b2d4e4
0110280e: 89 da                            mov edx, ebx
01102810: 83 3d 71 b1 f4 06 ff             cmp dword ptr [rip + 0x6f4b171], -1
01102817: 0f 85 08 f8 ff ff                jne 0x1102025
0110281d: 0f 57 c0                         xorps xmm0, xmm0
01102820: 0f 11 05 11 b1 f4 06             movups xmmword ptr [rip + 0x6f4b111], xmm0
01102827: c7 05 17 b1 f4 06 ff ff ff ff    mov dword ptr [rip + 0x6f4b117], 0xffffffff
01102831: 48 c7 05 10 b1 f4 06 00 00 00 00 mov qword ptr [rip + 0x6f4b110], 0
0110283c: 48 c7 05 0a b1 f4 06 00 00 00 00 mov qword ptr [rip + 0x6f4b10a], 0
01102847: 48 b8 00 00 80 3f 00 00 80 3f    movabs rax, 0x3f8000003f800000
01102851: 48 89 05 04 b1 f4 06             mov qword ptr [rip + 0x6f4b104], rax
01102858: c7 05 02 b1 f4 06 00 00 80 3f    mov dword ptr [rip + 0x6f4b102], 0x3f800000
01102862: 0f 11 05 ff b0 f4 06             movups xmmword ptr [rip + 0x6f4b0ff], xmm0
01102869: c7 05 05 b1 f4 06 00 00 00 00    mov dword ptr [rip + 0x6f4b105], 0
01102873: b8 ff ff ff ff                   mov eax, 0xffffffff
01102878: 48 89 05 fd b0 f4 06             mov qword ptr [rip + 0x6f4b0fd], rax
0110287f: 48 8d 0d aa 6a 05 00             lea rcx, [rip + 0x56aaa]
01102886: e8 01 53 a2 05                   call 0x6b27b8c
0110288b: 48 8d 0d f6 b0 f4 06             lea rcx, [rip + 0x6f4b0f6]
01102892: e8 c9 ac a2 05                   call 0x6b2d560
01102897: 89 da                            mov edx, ebx
01102899: e9 87 f7 ff ff                   jmp 0x1102025
0110289e: 48 8d 0d e3 b0 f4 06             lea rcx, [rip + 0x6f4b0e3]
011028a5: 89 d3                            mov ebx, edx
011028a7: e8 38 ac a2 05                   call 0x6b2d4e4
011028ac: 89 da                            mov edx, ebx
011028ae: 83 3d d3 b0 f4 06 ff             cmp dword ptr [rip + 0x6f4b0d3], -1
011028b5: 0f 85 da f9 ff ff                jne 0x1102295
011028bb: 0f 57 c0                         xorps xmm0, xmm0
011028be: 0f 11 05 73 b0 f4 06             movups xmmword ptr [rip + 0x6f4b073], xmm0
011028c5: c7 05 79 b0 f4 06 ff ff ff ff    mov dword ptr [rip + 0x6f4b079], 0xffffffff
011028cf: 48 c7 05 72 b0 f4 06 00 00 00 00 mov qword ptr [rip + 0x6f4b072], 0
011028da: 48 c7 05 6c b0 f4 06 00 00 00 00 mov qword ptr [rip + 0x6f4b06c], 0
011028e5: 48 b8 00 00 80 3f 00 00 80 3f    movabs rax, 0x3f8000003f800000
011028ef: 48 89 05 66 b0 f4 06             mov qword ptr [rip + 0x6f4b066], rax
011028f6: c7 05 64 b0 f4 06 00 00 80 3f    mov dword ptr [rip + 0x6f4b064], 0x3f800000
01102900: 0f 11 05 61 b0 f4 06             movups xmmword ptr [rip + 0x6f4b061], xmm0
01102907: c7 05 67 b0 f4 06 00 00 00 00    mov dword ptr [rip + 0x6f4b067], 0
01102911: b8 ff ff ff ff                   mov eax, 0xffffffff
01102916: 48 89 05 5f b0 f4 06             mov qword ptr [rip + 0x6f4b05f], rax
0110291d: 48 8d 0d 0c 6a 05 00             lea rcx, [rip + 0x56a0c]
01102924: e8 63 52 a2 05                   call 0x6b27b8c
01102929: 48 8d 0d 58 b0 f4 06             lea rcx, [rip + 0x6f4b058]
01102930: e8 2b ac a2 05                   call 0x6b2d560
01102935: 89 da                            mov edx, ebx
01102937: e9 59 f9 ff ff                   jmp 0x1102295
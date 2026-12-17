01128cd0: 41 57                            push r15
01128cd2: 41 56                            push r14
01128cd4: 56                               push rsi
01128cd5: 57                               push rdi
01128cd6: 55                               push rbp
01128cd7: 53                               push rbx
01128cd8: 48 81 ec 88 00 00 00             sub rsp, 0x88
01128cdf: 48 89 ce                         mov rsi, rcx
01128ce2: 8b 81 90 00 00 00                mov eax, dword ptr [rcx + 0x90]
01128ce8: a8 10                            test al, 0x10
01128cea: 75 68                            jne 0x1128d54
01128cec: 80 be 92 0e 00 00 00             cmp byte ptr [rsi + 0xe92], 0
01128cf3: 75 5f                            jne 0x1128d54
01128cf5: 48 8b 05 bc fc f1 06             mov rax, qword ptr [rip + 0x6f1fcbc]
01128cfc: 0f b6 80 f3 00 00 00             movzx eax, byte ptr [rax + 0xf3]
01128d03: 0f b6 0d b1 ab f0 06             movzx ecx, byte ptr [rip + 0x6f0abb1]
01128d0a: 08 c8                            or al, cl
01128d0c: a8 01                            test al, 1
01128d0e: 74 44                            je 0x1128d54
01128d10: 48 8b 05 c9 63 ef 06             mov rax, qword ptr [rip + 0x6ef63c9]
01128d17: 48 85 c0                         test rax, rax
01128d1a: 0f 84 ac 00 00 00                je 0x1128dcc
01128d20: 80 78 60 00                      cmp byte ptr [rax + 0x60], 0
01128d24: 0f 85 a2 00 00 00                jne 0x1128dcc
01128d2a: 4c 8b 0d bf 3e ef 06             mov r9, qword ptr [rip + 0x6ef3ebf]
01128d31: 4d 85 c9                         test r9, r9
01128d34: 0f 84 92 00 00 00                je 0x1128dcc
01128d3a: 45 8b 91 80 07 00 00             mov r10d, dword ptr [r9 + 0x780]
01128d41: 41 83 fa 02                      cmp r10d, 2
01128d45: 74 0d                            je 0x1128d54
01128d47: 45 8b 89 80 07 00 00             mov r9d, dword ptr [r9 + 0x780]
01128d4e: 41 83 f9 03                      cmp r9d, 3
01128d52: 75 78                            jne 0x1128dcc
01128d54: 8b 86 90 00 00 00                mov eax, dword ptr [rsi + 0x90]
01128d5a: 48 8d 0d 50 0e 69 06             lea rcx, [rip + 0x6690e50]
01128d61: 80 be 92 0e 00 00 00             cmp byte ptr [rsi + 0xe92], 0
01128d68: 48 8d 15 60 21 6b 06             lea rdx, [rip + 0x66b2160]
01128d6f: 48 0f 45 d1                      cmovne rdx, rcx
01128d73: a8 10                            test al, 0x10
01128d75: 48 0f 45 d1                      cmovne rdx, rcx
01128d79: 0f b7 46 08                      movzx eax, word ptr [rsi + 8]
01128d7d: 25 ff 07 00 00                   and eax, 0x7ff
01128d82: 48 89 44 24 48                   mov qword ptr [rsp + 0x48], rax
01128d87: c7 44 24 40 03 00 00 00          mov dword ptr [rsp + 0x40], 3
01128d8f: 48 89 54 24 58                   mov qword ptr [rsp + 0x58], rdx
01128d94: c7 44 24 50 01 00 00 00          mov dword ptr [rsp + 0x50], 1
01128d9c: 48 8d 15 cf 42 89 06             lea rdx, [rip + 0x68942cf]
01128da3: 4c 8d 44 24 40                   lea r8, [rsp + 0x40]
01128da8: b9 03 00 00 00                   mov ecx, 3
01128dad: 41 b9 02 00 00 00                mov r9d, 2
01128db3: e8 58 2d c8 02                   call 0x3dabb10
01128db8: 31 db                            xor ebx, ebx
01128dba: 89 d8                            mov eax, ebx
01128dbc: 48 81 c4 88 00 00 00             add rsp, 0x88
01128dc3: 5b                               pop rbx
01128dc4: 5d                               pop rbp
01128dc5: 5f                               pop rdi
01128dc6: 5e                               pop rsi
01128dc7: 41 5e                            pop r14
01128dc9: 41 5f                            pop r15
01128dcb: c3                               ret 
01128dcc: f6 c1 01                         test cl, 1
01128dcf: 74 12                            je 0x1128de3
01128dd1: 8b 8e 90 00 00 00                mov ecx, dword ptr [rsi + 0x90]
01128dd7: f7 c1 00 01 00 00                test ecx, 0x100
01128ddd: 0f 85 47 01 00 00                jne 0x1128f2a
01128de3: 48 85 c0                         test rax, rax
01128de6: 74 06                            je 0x1128dee
01128de8: 80 78 60 01                      cmp byte ptr [rax + 0x60], 1
01128dec: 75 1c                            jne 0x1128e0a
01128dee: 48 8b 0d c3 fb f1 06             mov rcx, qword ptr [rip + 0x6f1fbc3]
01128df5: 48 8b 89 10 04 00 00             mov rcx, qword ptr [rcx + 0x410]
01128dfc: 48 85 c9                         test rcx, rcx
01128dff: 74 6d                            je 0x1128e6e
01128e01: 80 b9 e9 05 00 00 01             cmp byte ptr [rcx + 0x5e9], 1
01128e08: 75 64                            jne 0x1128e6e
01128e0a: 0f b6 46 60                      movzx eax, byte ptr [rsi + 0x60]
01128e0e: 0f b7 4e 08                      movzx ecx, word ptr [rsi + 8]
01128e12: 81 e1 ff 07 00 00                and ecx, 0x7ff
01128e18: 8b 96 88 00 00 00                mov edx, dword ptr [rsi + 0x88]
01128e1e: 48 89 54 24 48                   mov qword ptr [rsp + 0x48], rdx
01128e23: c7 44 24 40 03 00 00 00          mov dword ptr [rsp + 0x40], 3
01128e2b: 48 89 4c 24 58                   mov qword ptr [rsp + 0x58], rcx
01128e30: c7 44 24 50 03 00 00 00          mov dword ptr [rsp + 0x50], 3
01128e38: 48 89 44 24 68                   mov qword ptr [rsp + 0x68], rax
01128e3d: c7 44 24 60 03 00 00 00          mov dword ptr [rsp + 0x60], 3
01128e45: 48 89 74 24 78                   mov qword ptr [rsp + 0x78], rsi
01128e4a: c7 44 24 70 06 00 00 00          mov dword ptr [rsp + 0x70], 6
01128e52: 48 8d 15 c7 2b 63 06             lea rdx, [rip + 0x6632bc7]
01128e59: 4c 8d 44 24 40                   lea r8, [rsp + 0x40]
01128e5e: b9 01 00 00 00                   mov ecx, 1
01128e63: 41 b9 04 00 00 00                mov r9d, 4
01128e69: e9 45 ff ff ff                   jmp 0x1128db3
01128e6e: 44 8b 8e 90 00 00 00             mov r9d, dword ptr [rsi + 0x90]
01128e75: 45 31 d2                         xor r10d, r10d
01128e78: 41 0f ba e1 08                   bt r9d, 8
01128e7d: 45 19 d2                         sbb r10d, r10d
01128e80: 41 83 ca fc                      or r10d, 0xfffffffc
01128e84: 44 21 92 d0 00 00 00             and dword ptr [rdx + 0xd0], r10d
01128e8b: 48 85 c9                         test rcx, rcx
01128e8e: 44 89 c5                         mov ebp, r8d
01128e91: 48 89 d7                         mov rdi, rdx
01128e94: 74 17                            je 0x1128ead
01128e96: 80 b9 e9 05 00 00 01             cmp byte ptr [rcx + 0x5e9], 1
01128e9d: 75 0e                            jne 0x1128ead
01128e9f: 80 b9 31 06 00 00 00             cmp byte ptr [rcx + 0x631], 0
01128ea6: 75 0e                            jne 0x1128eb6
01128ea8: e9 6c 01 00 00                   jmp 0x1129019
01128ead: 48 85 c0                         test rax, rax
01128eb0: 0f 84 63 01 00 00                je 0x1129019
01128eb6: 83 be 88 00 00 00 00             cmp dword ptr [rsi + 0x88], 0
01128ebd: 75 0e                            jne 0x1128ecd
01128ebf: 66 83 be 8c 00 00 00 0d          cmp word ptr [rsi + 0x8c], 0xd
01128ec7: 0f 85 4c 01 00 00                jne 0x1129019
01128ecd: 8b 86 90 00 00 00                mov eax, dword ptr [rsi + 0x90]
01128ed3: a9 14 00 00 01                   test eax, 0x1000014
01128ed8: 0f 85 3b 01 00 00                jne 0x1129019
01128ede: 66 83 be 08 0f 00 00 04          cmp word ptr [rsi + 0xf08], 4
01128ee6: 0f 84 2d 01 00 00                je 0x1129019
01128eec: 48 8b 06                         mov rax, qword ptr [rsi]
01128eef: 48 89 f1                         mov rcx, rsi
01128ef2: ff 90 58 04 00 00                call qword ptr [rax + 0x458]
01128ef8: 84 c0                            test al, al
01128efa: 0f 84 05 01 00 00                je 0x1129005
01128f00: 48 8b 05 f9 19 f2 06             mov rax, qword ptr [rip + 0x6f219f9]
01128f07: 80 b8 ed 2c 00 00 01             cmp byte ptr [rax + 0x2ced], 1
01128f0e: 48 89 fa                         mov rdx, rdi
01128f11: 0f 85 02 01 00 00                jne 0x1129019
01128f17: 48 83 be 10 10 00 00 00          cmp qword ptr [rsi + 0x1010], 0
01128f1f: 0f 85 ed 00 00 00                jne 0x1129012
01128f25: e9 ef 00 00 00                   jmp 0x1129019
01128f2a: 8b 05 4c 9e f0 06                mov eax, dword ptr [rip + 0x6f09e4c]
01128f30: 85 c0                            test eax, eax
01128f32: 74 68                            je 0x1128f9c
01128f34: 8b 05 4a a2 f0 06                mov eax, dword ptr [rip + 0x6f0a24a]
01128f3a: 85 c0                            test eax, eax
01128f3c: 74 5e                            je 0x1128f9c
01128f3e: 8b 05 18 58 f6 06                mov eax, dword ptr [rip + 0x6f65818]
01128f44: 85 c0                            test eax, eax
01128f46: 74 54                            je 0x1128f9c
01128f48: f6 82 d0 00 00 00 40             test byte ptr [rdx + 0xd0], 0x40
01128f4f: 0f 85 9b 00 00 00                jne 0x1128ff0
01128f55: 48 8b 86 98 0f 00 00             mov rax, qword ptr [rsi + 0xf98]
01128f5c: 48 8b 40 10                      mov rax, qword ptr [rax + 0x10]
01128f60: 48 85 c0                         test rax, rax
01128f63: 48 8d 0d e3 e1 8d 06             lea rcx, [rip + 0x68de1e3]
01128f6a: 48 0f 44 c1                      cmove rax, rcx
01128f6e: 48 8b 52 50                      mov rdx, qword ptr [rdx + 0x50]
01128f72: 48 89 44 24 48                   mov qword ptr [rsp + 0x48], rax
01128f77: c7 44 24 40 01 00 00 00          mov dword ptr [rsp + 0x40], 1
01128f7f: 48 85 d2                         test rdx, rdx
01128f82: 48 0f 44 d1                      cmove rdx, rcx
01128f86: 48 89 54 24 58                   mov qword ptr [rsp + 0x58], rdx
01128f8b: c7 44 24 50 01 00 00 00          mov dword ptr [rsp + 0x50], 1
01128f93: 48 8d 15 2b de 8a 06             lea rdx, [rip + 0x68ade2b]
01128f9a: eb 45                            jmp 0x1128fe1
01128f9c: 48 8b 86 98 0f 00 00             mov rax, qword ptr [rsi + 0xf98]
01128fa3: 48 8b 40 10                      mov rax, qword ptr [rax + 0x10]
01128fa7: 48 85 c0                         test rax, rax
01128faa: 48 8d 0d 9c e1 8d 06             lea rcx, [rip + 0x68de19c]
01128fb1: 48 0f 44 c1                      cmove rax, rcx
01128fb5: 48 8b 52 50                      mov rdx, qword ptr [rdx + 0x50]
01128fb9: 48 89 44 24 48                   mov qword ptr [rsp + 0x48], rax
01128fbe: c7 44 24 40 01 00 00 00          mov dword ptr [rsp + 0x40], 1
01128fc6: 48 85 d2                         test rdx, rdx
01128fc9: 48 0f 44 d1                      cmove rdx, rcx
01128fcd: 48 89 54 24 58                   mov qword ptr [rsp + 0x58], rdx
01128fd2: c7 44 24 50 01 00 00 00          mov dword ptr [rsp + 0x50], 1
01128fda: 48 8d 15 1e de 8a 06             lea rdx, [rip + 0x68ade1e]
01128fe1: 4c 8d 44 24 40                   lea r8, [rsp + 0x40]
01128fe6: b9 01 00 00 00                   mov ecx, 1
01128feb: e9 bd fd ff ff                   jmp 0x1128dad
01128ff0: 48 8b 05 e9 60 ef 06             mov rax, qword ptr [rip + 0x6ef60e9]
01128ff7: 48 85 c0                         test rax, rax
01128ffa: 0f 85 e8 fd ff ff                jne 0x1128de8
01129000: e9 e9 fd ff ff                   jmp 0x1128dee
01129005: 48 83 be 10 10 00 00 00          cmp qword ptr [rsi + 0x1010], 0
0112900d: 48 89 fa                         mov rdx, rdi
01129010: 74 07                            je 0x1129019
01129012: 80 8a d0 00 00 00 08             or byte ptr [rdx + 0xd0], 8
01129019: 48 8b 05 98 f9 f1 06             mov rax, qword ptr [rip + 0x6f1f998]
01129020: 48 8b 80 10 04 00 00             mov rax, qword ptr [rax + 0x410]
01129027: 48 85 c0                         test rax, rax
0112902a: 74 14                            je 0x1129040
0112902c: 80 b8 e9 05 00 00 01             cmp byte ptr [rax + 0x5e9], 1
01129033: 75 0b                            jne 0x1129040
01129035: 80 b8 31 06 00 00 00             cmp byte ptr [rax + 0x631], 0
0112903c: 75 0c                            jne 0x112904a
0112903e: eb 1d                            jmp 0x112905d
01129040: 48 83 3d 98 60 ef 06 00          cmp qword ptr [rip + 0x6ef6098], 0
01129048: 74 13                            je 0x112905d
0112904a: 8b 82 d0 00 00 00                mov eax, dword ptr [rdx + 0xd0]
01129050: a8 20                            test al, 0x20
01129052: 75 09                            jne 0x112905d
01129054: 83 c8 10                         or eax, 0x10
01129057: 89 82 d0 00 00 00                mov dword ptr [rdx + 0xd0], eax
0112905d: 48 8b 06                         mov rax, qword ptr [rsi]
01129060: 48 89 f1                         mov rcx, rsi
01129063: ff 90 58 04 00 00                call qword ptr [rax + 0x458]
01129069: 48 89 fa                         mov rdx, rdi
0112906c: 84 c0                            test al, al
0112906e: 74 0e                            je 0x112907e
01129070: 80 8a d1 00 00 00 04             or byte ptr [rdx + 0xd1], 4
01129077: c6 82 a9 01 00 00 01             mov byte ptr [rdx + 0x1a9], 1
0112907e: 48 83 3d 5a 60 ef 06 00          cmp qword ptr [rip + 0x6ef605a], 0
01129086: 75 34                            jne 0x11290bc
01129088: 48 8b 86 b8 09 00 00             mov rax, qword ptr [rsi + 0x9b8]
0112908f: 80 b8 e0 00 00 00 01             cmp byte ptr [rax + 0xe0], 1
01129096: 75 24                            jne 0x11290bc
01129098: f3 0f 10 80 dc 00 00 00          movss xmm0, dword ptr [rax + 0xdc]
011290a0: f3 0f 11 82 dc 00 00 00          movss dword ptr [rdx + 0xdc], xmm0
011290a8: 0f b6 80 e1 00 00 00             movzx eax, byte ptr [rax + 0xe1]
011290af: 88 82 e1 00 00 00                mov byte ptr [rdx + 0xe1], al
011290b5: c6 82 e0 00 00 00 01             mov byte ptr [rdx + 0xe0], 1
011290bc: f3 0f 10 82 dc 00 00 00          movss xmm0, dword ptr [rdx + 0xdc]
011290c4: f3 0f 11 44 24 40                movss dword ptr [rsp + 0x40], xmm0
011290ca: f3 0f 10 8e 98 0a 00 00          movss xmm1, dword ptr [rsi + 0xa98]
011290d2: 0f 2e c8                         ucomiss xmm1, xmm0
011290d5: 74 25                            je 0x11290fc
011290d7: 48 8d 8e 78 0a 00 00             lea rcx, [rsi + 0xa78]
011290de: 4c 8d 44 24 40                   lea r8, [rsp + 0x40]
011290e3: 48 89 f2                         mov rdx, rsi
011290e6: e8 05 6b e2 01                   call 0x2f4fbf0
011290eb: 48 89 fa                         mov rdx, rdi
011290ee: f3 0f 10 44 24 40                movss xmm0, dword ptr [rsp + 0x40]
011290f4: f3 0f 11 86 98 0a 00 00          movss dword ptr [rsi + 0xa98], xmm0
011290fc: 0f b6 82 e1 00 00 00             movzx eax, byte ptr [rdx + 0xe1]
01129103: 88 44 24 40                      mov byte ptr [rsp + 0x40], al
01129107: 38 86 c0 0a 00 00                cmp byte ptr [rsi + 0xac0], al
0112910d: 74 22                            je 0x1129131
0112910f: 48 8d 8e a0 0a 00 00             lea rcx, [rsi + 0xaa0]
01129116: 4c 8d 44 24 40                   lea r8, [rsp + 0x40]
0112911b: 48 89 f2                         mov rdx, rsi
0112911e: e8 cd 6a e2 01                   call 0x2f4fbf0
01129123: 48 89 fa                         mov rdx, rdi
01129126: 0f b6 44 24 40                   movzx eax, byte ptr [rsp + 0x40]
0112912b: 88 86 c0 0a 00 00                mov byte ptr [rsi + 0xac0], al
01129131: f3 0f 10 82 e4 00 00 00          movss xmm0, dword ptr [rdx + 0xe4]
01129139: f3 0f 11 44 24 40                movss dword ptr [rsp + 0x40], xmm0
0112913f: f3 0f 10 8e e8 0a 00 00          movss xmm1, dword ptr [rsi + 0xae8]
01129147: 0f 2e c8                         ucomiss xmm1, xmm0
0112914a: 74 25                            je 0x1129171
0112914c: 48 8d 8e c8 0a 00 00             lea rcx, [rsi + 0xac8]
01129153: 4c 8d 44 24 40                   lea r8, [rsp + 0x40]
01129158: 48 89 f2                         mov rdx, rsi
0112915b: e8 90 6a e2 01                   call 0x2f4fbf0
01129160: 48 89 fa                         mov rdx, rdi
01129163: f3 0f 10 44 24 40                movss xmm0, dword ptr [rsp + 0x40]
01129169: f3 0f 11 86 e8 0a 00 00          movss dword ptr [rsi + 0xae8], xmm0
01129171: 0f b6 82 ec 00 00 00             movzx eax, byte ptr [rdx + 0xec]
01129178: 3c ff                            cmp al, 0xff
0112917a: 0f 84 62 01 00 00                je 0x11292e2
01129180: 48 8b 8e b8 09 00 00             mov rcx, qword ptr [rsi + 0x9b8]
01129187: 88 81 ec 00 00 00                mov byte ptr [rcx + 0xec], al
0112918d: e8 8e af cc ff                   call 0xdf4120
01129192: b3 01                            mov bl, 1
01129194: 41 b6 01                         mov r14b, 1
01129197: 84 c0                            test al, al
01129199: 0f 84 84 00 00 00                je 0x1129223
0112919f: 48 8b 86 10 10 00 00             mov rax, qword ptr [rsi + 0x1010]
011291a6: 48 85 c0                         test rax, rax
011291a9: 74 10                            je 0x11291bb
011291ab: 48 8b 80 d8 00 00 00             mov rax, qword ptr [rax + 0xd8]
011291b2: 48 83 38 00                      cmp qword ptr [rax], 0
011291b6: 41 b6 01                         mov r14b, 1
011291b9: 74 68                            je 0x1129223
011291bb: 8b 96 88 00 00 00                mov edx, dword ptr [rsi + 0x88]
011291c1: 48 8d 05 e2 a6 63 06             lea rax, [rip + 0x663a6e2]
011291c8: 48 89 44 24 40                   mov qword ptr [rsp + 0x40], rax
011291cd: c7 44 24 48 67 9f 32 79          mov dword ptr [rsp + 0x48], 0x79329f67
011291d5: 48 8d 84 24 84 00 00 00          lea rax, [rsp + 0x84]
011291dd: 48 89 44 24 30                   mov qword ptr [rsp + 0x30], rax
011291e2: 48 8d 84 24 82 00 00 00          lea rax, [rsp + 0x82]
011291ea: 48 89 44 24 28                   mov qword ptr [rsp + 0x28], rax
011291ef: c7 44 24 20 01 00 00 00          mov dword ptr [rsp + 0x20], 1
011291f7: 48 8d 0d 8a cd 04 07             lea rcx, [rip + 0x704cd8a]
011291fe: 4c 8d 44 24 40                   lea r8, [rsp + 0x40]
01129203: 41 b9 3d 95 94 c8                mov r9d, 0xc894953d
01129209: e8 22 0d 1f ff                   call 0x319f30
0112920e: 48 85 c0                         test rax, rax
01129211: 0f 84 a3 fb ff ff                je 0x1128dba
01129217: f6 00 01                         test byte ptr [rax], 1
0112921a: 0f 84 9a fb ff ff                je 0x1128dba
01129220: 45 31 f6                         xor r14d, r14d
01129223: 0f b6 46 60                      movzx eax, byte ptr [rsi + 0x60]
01129227: 48 8b 8e b8 09 00 00             mov rcx, qword ptr [rsi + 0x9b8]
0112922e: 8b 91 ac 01 00 00                mov edx, dword ptr [rcx + 0x1ac]
01129234: 39 c2                            cmp edx, eax
01129236: 41 89 d7                         mov r15d, edx
01129239: 44 0f 44 f8                      cmove r15d, eax
0112923d: 85 d2                            test edx, edx
0112923f: 44 0f 48 f8                      cmovs r15d, eax
01129243: 48 89 fa                         mov rdx, rdi
01129246: e8 15 6f 3e ff                   call 0x510160
0112924b: 41 8d 47 01                      lea eax, [r15 + 1]
0112924f: 24 0f                            and al, 0xf
01129251: 44 89 f9                         mov ecx, r15d
01129254: 80 e1 f0                         and cl, 0xf0
01129257: 80 c1 10                         add cl, 0x10
0112925a: 45 84 f6                         test r14b, r14b
0112925d: ba 0f 00 00 00                   mov edx, 0xf
01129262: 41 b8 f0 00 00 00                mov r8d, 0xf0
01129268: 44 0f 45 c2                      cmovne r8d, edx
0112926c: 0f b6 c9                         movzx ecx, cl
0112926f: 0f b6 c0                         movzx eax, al
01129272: 0f 45 c1                         cmovne eax, ecx
01129275: 45 21 f8                         and r8d, r15d
01129278: 41 09 c0                         or r8d, eax
0112927b: 41 0f b6 c0                      movzx eax, r8b
0112927f: 48 8b 96 b8 09 00 00             mov rdx, qword ptr [rsi + 0x9b8]
01129286: 89 82 ac 01 00 00                mov dword ptr [rdx + 0x1ac], eax
0112928c: 40 84 ed                         test bpl, bpl
0112928f: 0f 84 25 fb ff ff                je 0x1128dba
01129295: 0f b7 82 ca 01 00 00             movzx eax, word ptr [rdx + 0x1ca]
0112929c: a8 02                            test al, 2
0112929e: 74 0c                            je 0x11292ac
011292a0: 25 fd ff 00 00                   and eax, 0xfffd
011292a5: 66 89 82 ca 01 00 00             mov word ptr [rdx + 0x1ca], ax
011292ac: 48 8d 8a c8 01 00 00             lea rcx, [rdx + 0x1c8]
011292b3: 4c 8d 82 e8 01 00 00             lea r8, [rdx + 0x1e8]
011292ba: e8 31 69 e2 01                   call 0x2f4fbf0
011292bf: 48 8b 8e b8 09 00 00             mov rcx, qword ptr [rsi + 0x9b8]
011292c6: b2 ff                            mov dl, 0xff
011292c8: 45 31 c0                         xor r8d, r8d
011292cb: e8 70 c9 50 ff                   call 0x635c40
011292d0: 48 89 f1                         mov rcx, rsi
011292d3: b2 ff                            mov dl, 0xff
011292d5: 45 31 c0                         xor r8d, r8d
011292d8: e8 63 c9 50 ff                   call 0x635c40
011292dd: e9 d8 fa ff ff                   jmp 0x1128dba
011292e2: 48 8b 05 cf f6 f1 06             mov rax, qword ptr [rip + 0x6f1f6cf]
011292e9: 48 8b 88 98 05 00 00             mov rcx, qword ptr [rax + 0x598]
011292f0: b0 ff                            mov al, 0xff
011292f2: 48 85 c9                         test rcx, rcx
011292f5: 0f 84 85 fe ff ff                je 0x1129180
011292fb: 80 b9 66 01 00 00 01             cmp byte ptr [rcx + 0x166], 1
01129302: 0f 85 78 fe ff ff                jne 0x1129180
01129308: c6 82 ec 00 00 00 01             mov byte ptr [rdx + 0xec], 1
0112930f: b0 01                            mov al, 1
01129311: e9 6a fe ff ff                   jmp 0x1129180
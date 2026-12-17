006160b0: 41 57                            push r15
006160b2: 41 56                            push r14
006160b4: 41 55                            push r13
006160b6: 41 54                            push r12
006160b8: 56                               push rsi
006160b9: 57                               push rdi
006160ba: 55                               push rbp
006160bb: 53                               push rbx
006160bc: 48 81 ec 98 00 00 00             sub rsp, 0x98
006160c3: 0f 29 b4 24 80 00 00 00          movaps xmmword ptr [rsp + 0x80], xmm6
006160cb: 48 89 ce                         mov rsi, rcx
006160ce: 83 b9 1c 0c 00 00 00             cmp dword ptr [rcx + 0xc1c], 0
006160d5: 0f 85 5f 01 00 00                jne 0x61623a
006160db: 83 be 20 0c 00 00 00             cmp dword ptr [rsi + 0xc20], 0
006160e2: 0f 85 52 01 00 00                jne 0x61623a
006160e8: 83 be 24 0c 00 00 00             cmp dword ptr [rsi + 0xc24], 0
006160ef: 0f 85 45 01 00 00                jne 0x61623a
006160f5: 83 be 28 0c 00 00 00             cmp dword ptr [rsi + 0xc28], 0
006160fc: 0f 85 38 01 00 00                jne 0x61623a
00616102: 83 be 2c 0c 00 00 00             cmp dword ptr [rsi + 0xc2c], 0
00616109: 0f 85 2b 01 00 00                jne 0x61623a
0061610f: 83 be 30 0c 00 00 00             cmp dword ptr [rsi + 0xc30], 0
00616116: 0f 85 1e 01 00 00                jne 0x61623a
0061611c: 83 be 34 0c 00 00 00             cmp dword ptr [rsi + 0xc34], 0
00616123: 0f 85 11 01 00 00                jne 0x61623a
00616129: 83 be 38 0c 00 00 00             cmp dword ptr [rsi + 0xc38], 0
00616130: 0f 85 04 01 00 00                jne 0x61623a
00616136: 83 be 3c 0c 00 00 00             cmp dword ptr [rsi + 0xc3c], 0
0061613d: 0f 85 f7 00 00 00                jne 0x61623a
00616143: 83 be 40 0c 00 00 00             cmp dword ptr [rsi + 0xc40], 0
0061614a: 0f 85 ea 00 00 00                jne 0x61623a
00616150: 83 be 44 0c 00 00 00             cmp dword ptr [rsi + 0xc44], 0
00616157: 0f 85 dd 00 00 00                jne 0x61623a
0061615d: 83 be 48 0c 00 00 00             cmp dword ptr [rsi + 0xc48], 0
00616164: 0f 85 d0 00 00 00                jne 0x61623a
0061616a: 83 be 4c 0c 00 00 00             cmp dword ptr [rsi + 0xc4c], 0
00616171: 0f 85 c3 00 00 00                jne 0x61623a
00616177: 83 be 50 0c 00 00 00             cmp dword ptr [rsi + 0xc50], 0
0061617e: 0f 85 b6 00 00 00                jne 0x61623a
00616184: 83 be 54 0c 00 00 00             cmp dword ptr [rsi + 0xc54], 0
0061618b: 0f 85 a9 00 00 00                jne 0x61623a
00616191: 83 be 58 0c 00 00 00             cmp dword ptr [rsi + 0xc58], 0
00616198: 0f 85 9c 00 00 00                jne 0x61623a
0061619e: 83 be 5c 0c 00 00 00             cmp dword ptr [rsi + 0xc5c], 0
006161a5: 0f 85 8f 00 00 00                jne 0x61623a
006161ab: 83 be 60 0c 00 00 00             cmp dword ptr [rsi + 0xc60], 0
006161b2: 0f 85 82 00 00 00                jne 0x61623a
006161b8: 83 be 64 0c 00 00 00             cmp dword ptr [rsi + 0xc64], 0
006161bf: 75 79                            jne 0x61623a
006161c1: 83 be 68 0c 00 00 00             cmp dword ptr [rsi + 0xc68], 0
006161c8: 75 70                            jne 0x61623a
006161ca: 83 be 6c 0c 00 00 00             cmp dword ptr [rsi + 0xc6c], 0
006161d1: 75 67                            jne 0x61623a
006161d3: 83 be 70 0c 00 00 00             cmp dword ptr [rsi + 0xc70], 0
006161da: 75 5e                            jne 0x61623a
006161dc: 83 be 74 0c 00 00 00             cmp dword ptr [rsi + 0xc74], 0
006161e3: 75 55                            jne 0x61623a
006161e5: 83 be 78 0c 00 00 00             cmp dword ptr [rsi + 0xc78], 0
006161ec: 75 4c                            jne 0x61623a
006161ee: 83 be 7c 0c 00 00 00             cmp dword ptr [rsi + 0xc7c], 0
006161f5: 75 43                            jne 0x61623a
006161f7: 83 be 80 0c 00 00 00             cmp dword ptr [rsi + 0xc80], 0
006161fe: 75 3a                            jne 0x61623a
00616200: 83 be 84 0c 00 00 00             cmp dword ptr [rsi + 0xc84], 0
00616207: 75 31                            jne 0x61623a
00616209: 83 be 88 0c 00 00 00             cmp dword ptr [rsi + 0xc88], 0
00616210: 75 28                            jne 0x61623a
00616212: 83 be 8c 0c 00 00 00             cmp dword ptr [rsi + 0xc8c], 0
00616219: 75 1f                            jne 0x61623a
0061621b: 83 be 90 0c 00 00 00             cmp dword ptr [rsi + 0xc90], 0
00616222: 75 16                            jne 0x61623a
00616224: 83 be 94 0c 00 00 00             cmp dword ptr [rsi + 0xc94], 0
0061622b: 75 0d                            jne 0x61623a
0061622d: 83 be 98 0c 00 00 00             cmp dword ptr [rsi + 0xc98], 0
00616234: 0f 84 e0 02 00 00                je 0x61651a
0061623a: 48 89 f1                         mov rcx, rsi
0061623d: e8 1e e3 ff ff                   call 0x614560
00616242: 0f b6 4e 08                      movzx ecx, byte ptr [rsi + 8]
00616246: 48 85 c0                         test rax, rax
00616249: 48 8d 15 fd 0e 3f 07             lea rdx, [rip + 0x73f0efd]
00616250: 48 0f 44 c2                      cmove rax, rdx
00616254: 48 89 44 24 38                   mov qword ptr [rsp + 0x38], rax
00616259: c7 44 24 30 01 00 00 00          mov dword ptr [rsp + 0x30], 1
00616261: 48 89 4c 24 48                   mov qword ptr [rsp + 0x48], rcx
00616266: c7 44 24 40 03 00 00 00          mov dword ptr [rsp + 0x40], 3
0061626e: 48 63 86 18 0c 00 00             movsxd rax, dword ptr [rsi + 0xc18]
00616275: 48 89 44 24 58                   mov qword ptr [rsp + 0x58], rax
0061627a: c7 44 24 50 03 00 00 00          mov dword ptr [rsp + 0x50], 3
00616282: 48 8b 3d d7 e8 b5 07             mov rdi, qword ptr [rip + 0x7b5e8d7]
00616289: 48 8d 0d 11 0e 25 07             lea rcx, [rip + 0x7250e11]
00616290: 48 8d 54 24 30                   lea rdx, [rsp + 0x30]
00616295: 41 b8 03 00 00 00                mov r8d, 3
0061629b: e8 10 a6 9f 02                   call 0x30108b0
006162a0: 89 c3                            mov ebx, eax
006162a2: 45 31 e4                         xor r12d, r12d
006162a5: ff c3                            inc ebx
006162a7: 48 89 7c 24 60                   mov qword ptr [rsp + 0x60], rdi
006162ac: 75 07                            jne 0x6162b5
006162ae: 45 31 f6                         xor r14d, r14d
006162b1: 31 ed                            xor ebp, ebp
006162b3: eb 1c                            jmp 0x6162d1
006162b5: 83 fb 11                         cmp ebx, 0x11
006162b8: 41 be 10 00 00 00                mov r14d, 0x10
006162be: 44 0f 43 f3                      cmovae r14d, ebx
006162c2: 48 8b 07                         mov rax, qword ptr [rdi]
006162c5: 48 89 f9                         mov rcx, rdi
006162c8: 4c 89 f2                         mov rdx, r14
006162cb: ff 50 18                         call qword ptr [rax + 0x18]
006162ce: 48 89 c5                         mov rbp, rax
006162d1: 48 8d 86 18 0c 00 00             lea rax, [rsi + 0xc18]
006162d8: 48 89 44 24 68                   mov qword ptr [rsp + 0x68], rax
006162dd: c7 44 24 20 03 00 00 00          mov dword ptr [rsp + 0x20], 3
006162e5: 4c 8d 05 b5 0d 25 07             lea r8, [rip + 0x7250db5]
006162ec: 4c 8d 6c 24 30                   lea r13, [rsp + 0x30]
006162f1: 48 89 e9                         mov rcx, rbp
006162f4: 89 da                            mov edx, ebx
006162f6: 4d 89 e9                         mov r9, r13
006162f9: e8 e2 b1 9f 02                   call 0x30114e0
006162fe: 48 8d 0d d4 0d 25 07             lea rcx, [rip + 0x7250dd4]
00616305: 31 ff                            xor edi, edi
00616307: 48 89 74 24 78                   mov qword ptr [rsp + 0x78], rsi
0061630c: eb 45                            jmp 0x616353
0061630e: 66 90                            nop 
00616310: 4c 89 fd                         mov rbp, r15
00616313: 41 ff c5                         inc r13d
00616316: 48 63 ce                         movsxd rcx, esi
00616319: 48 01 e9                         add rcx, rbp
0061631c: c7 44 24 20 01 00 00 00          mov dword ptr [rsp + 0x20], 1
00616324: 44 89 ea                         mov edx, r13d
00616327: 48 8d 35 ab 0d 25 07             lea rsi, [rip + 0x7250dab]
0061632e: 49 89 f0                         mov r8, rsi
00616331: 4c 8d 6c 24 30                   lea r13, [rsp + 0x30]
00616336: 4d 89 e9                         mov r9, r13
00616339: e8 a2 b1 9f 02                   call 0x30114e0
0061633e: 48 89 f1                         mov rcx, rsi
00616341: 48 ff c7                         inc rdi
00616344: 48 83 ff 20                      cmp rdi, 0x20
00616348: 48 8b 74 24 78                   mov rsi, qword ptr [rsp + 0x78]
0061634d: 0f 84 4d 01 00 00                je 0x6164a0
00616353: 49 89 ef                         mov r15, rbp
00616356: 89 dd                            mov ebp, ebx
00616358: 48 63 84 be 1c 0c 00 00          movsxd rax, dword ptr [rsi + rdi*4 + 0xc1c]
00616360: 48 89 44 24 38                   mov qword ptr [rsp + 0x38], rax
00616365: c7 44 24 30 03 00 00 00          mov dword ptr [rsp + 0x30], 3
0061636d: 89 de                            mov esi, ebx
0061636f: 83 ee 01                         sub esi, 1
00616372: 41 0f 42 f4                      cmovb esi, r12d
00616376: 4c 89 ea                         mov rdx, r13
00616379: 41 b8 01 00 00 00                mov r8d, 1
0061637f: e8 2c a5 9f 02                   call 0x30108b0
00616384: 41 89 c5                         mov r13d, eax
00616387: 42 8d 1c 2e                      lea ebx, [rsi + r13]
0061638b: ff c3                            inc ebx
0061638d: 39 eb                            cmp ebx, ebp
0061638f: 0f 86 7b ff ff ff                jbe 0x616310
00616395: 44 39 f3                         cmp ebx, r14d
00616398: 0f 86 72 ff ff ff                jbe 0x616310
0061639e: 85 ed                            test ebp, ebp
006163a0: 0f 84 9a 00 00 00                je 0x616440
006163a6: 89 e9                            mov ecx, ebp
006163a8: 48 8d 41 01                      lea rax, [rcx + 1]
006163ac: 48 d1 e8                         shr rax, 1
006163af: 01 c8                            add eax, ecx
006163b1: 48 89 4c 24 70                   mov qword ptr [rsp + 0x70], rcx
006163b6: 44 8d 34 09                      lea r14d, [rcx + rcx]
006163ba: 81 fd 00 10 00 00                cmp ebp, 0x1000
006163c0: 44 0f 43 f0                      cmovae r14d, eax
006163c4: 41 39 de                         cmp r14d, ebx
006163c7: 44 0f 46 f3                      cmovbe r14d, ebx
006163cb: 4d 85 ff                         test r15, r15
006163ce: 74 2a                            je 0x6163fa
006163d0: 41 83 fe 11                      cmp r14d, 0x11
006163d4: b8 10 00 00 00                   mov eax, 0x10
006163d9: 44 0f 42 f0                      cmovb r14d, eax
006163dd: 48 8b 4c 24 60                   mov rcx, qword ptr [rsp + 0x60]
006163e2: 48 8b 01                         mov rax, qword ptr [rcx]
006163e5: 4c 89 fa                         mov rdx, r15
006163e8: 4d 89 f0                         mov r8, r14
006163eb: ff 50 38                         call qword ptr [rax + 0x38]
006163ee: 48 89 c5                         mov rbp, rax
006163f1: 48 85 c0                         test rax, rax
006163f4: 0f 85 19 ff ff ff                jne 0x616313
006163fa: 41 83 fe 11                      cmp r14d, 0x11
006163fe: b8 10 00 00 00                   mov eax, 0x10
00616403: 44 0f 42 f0                      cmovb r14d, eax
00616407: 4c 8b 64 24 60                   mov r12, qword ptr [rsp + 0x60]
0061640c: 49 8b 04 24                      mov rax, qword ptr [r12]
00616410: 4c 89 e1                         mov rcx, r12
00616413: 4c 89 f2                         mov rdx, r14
00616416: ff 50 18                         call qword ptr [rax + 0x18]
00616419: 48 89 c5                         mov rbp, rax
0061641c: 48 89 c1                         mov rcx, rax
0061641f: 4c 89 fa                         mov rdx, r15
00616422: 4c 8b 44 24 70                   mov r8, qword ptr [rsp + 0x70]
00616427: e8 84 f1 59 06                   call 0x6bb55b0
0061642c: 4d 85 ff                         test r15, r15
0061642f: 74 67                            je 0x616498
00616431: 49 8b 04 24                      mov rax, qword ptr [r12]
00616435: 4c 89 e1                         mov rcx, r12
00616438: 4c 89 fa                         mov rdx, r15
0061643b: ff 50 40                         call qword ptr [rax + 0x40]
0061643e: eb 58                            jmp 0x616498
00616440: 83 fb 11                         cmp ebx, 0x11
00616443: 41 be 10 00 00 00                mov r14d, 0x10
00616449: 44 0f 43 f3                      cmovae r14d, ebx
0061644d: 45 89 f4                         mov r12d, r14d
00616450: 4d 85 ff                         test r15, r15
00616453: 48 8b 6c 24 60                   mov rbp, qword ptr [rsp + 0x60]
00616458: 74 2e                            je 0x616488
0061645a: 81 fb 00 10 00 00                cmp ebx, 0x1000
00616460: 72 19                            jb 0x61647b
00616462: 48 8b 45 00                      mov rax, qword ptr [rbp]
00616466: 48 89 e9                         mov rcx, rbp
00616469: 4c 89 fa                         mov rdx, r15
0061646c: 4d 89 e0                         mov r8, r12
0061646f: ff 50 30                         call qword ptr [rax + 0x30]
00616472: 84 c0                            test al, al
00616474: 74 05                            je 0x61647b
00616476: 4c 89 fd                         mov rbp, r15
00616479: eb 1d                            jmp 0x616498
0061647b: 48 8b 45 00                      mov rax, qword ptr [rbp]
0061647f: 48 89 e9                         mov rcx, rbp
00616482: 4c 89 fa                         mov rdx, r15
00616485: ff 50 40                         call qword ptr [rax + 0x40]
00616488: 48 8b 45 00                      mov rax, qword ptr [rbp]
0061648c: 48 89 e9                         mov rcx, rbp
0061648f: 4c 89 e2                         mov rdx, r12
00616492: ff 50 18                         call qword ptr [rax + 0x18]
00616495: 48 89 c5                         mov rbp, rax
00616498: 45 31 e4                         xor r12d, r12d
0061649b: e9 73 fe ff ff                   jmp 0x616313
006164a0: 85 db                            test ebx, ebx
006164a2: 48 8d 05 a4 0c 3f 07             lea rax, [rip + 0x73f0ca4]
006164a9: 48 0f 45 c5                      cmovne rax, rbp
006164ad: 48 89 44 24 38                   mov qword ptr [rsp + 0x38], rax
006164b2: c7 44 24 30 01 00 00 00          mov dword ptr [rsp + 0x30], 1
006164ba: 48 8d 15 26 a8 10 07             lea rdx, [rip + 0x710a826]
006164c1: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
006164c6: b9 4d 55 4c 50                   mov ecx, 0x504c554d
006164cb: 41 b9 01 00 00 00                mov r9d, 1
006164d1: e8 3a 56 79 03                   call 0x3dabb10
006164d6: 0f 57 c0                         xorps xmm0, xmm0
006164d9: 48 8b 44 24 68                   mov rax, qword ptr [rsp + 0x68]
006164de: 0f 11 40 70                      movups xmmword ptr [rax + 0x70], xmm0
006164e2: 0f 11 40 60                      movups xmmword ptr [rax + 0x60], xmm0
006164e6: 0f 11 40 50                      movups xmmword ptr [rax + 0x50], xmm0
006164ea: 0f 11 40 40                      movups xmmword ptr [rax + 0x40], xmm0
006164ee: 0f 11 40 30                      movups xmmword ptr [rax + 0x30], xmm0
006164f2: 0f 11 40 20                      movups xmmword ptr [rax + 0x20], xmm0
006164f6: 0f 11 40 10                      movups xmmword ptr [rax + 0x10], xmm0
006164fa: 0f 11 00                         movups xmmword ptr [rax], xmm0
006164fd: c7 80 80 00 00 00 00 00 00 00    mov dword ptr [rax + 0x80], 0
00616507: 48 85 ed                         test rbp, rbp
0061650a: 74 0e                            je 0x61651a
0061650c: 48 8b 4c 24 60                   mov rcx, qword ptr [rsp + 0x60]
00616511: 48 8b 01                         mov rax, qword ptr [rcx]
00616514: 48 89 ea                         mov rdx, rbp
00616517: ff 50 40                         call qword ptr [rax + 0x40]
0061651a: 48 8b 96 d0 0c 00 00             mov rdx, qword ptr [rsi + 0xcd0]
00616521: 48 8b 8e d8 0c 00 00             mov rcx, qword ptr [rsi + 0xcd8]
00616528: 48 c7 86 d0 0c 00 00 00 00 00 00 mov qword ptr [rsi + 0xcd0], 0
00616533: 48 c7 86 e0 0c 00 00 00 00 00 00 mov qword ptr [rsi + 0xce0], 0
0061653e: 48 85 d2                         test rdx, rdx
00616541: 74 06                            je 0x616549
00616543: 48 8b 01                         mov rax, qword ptr [rcx]
00616546: ff 50 40                         call qword ptr [rax + 0x40]
00616549: 48 8b 96 e8 0c 00 00             mov rdx, qword ptr [rsi + 0xce8]
00616550: 48 8b 8e f0 0c 00 00             mov rcx, qword ptr [rsi + 0xcf0]
00616557: 48 c7 86 e8 0c 00 00 00 00 00 00 mov qword ptr [rsi + 0xce8], 0
00616562: 48 c7 86 f8 0c 00 00 00 00 00 00 mov qword ptr [rsi + 0xcf8], 0
0061656d: 48 85 d2                         test rdx, rdx
00616570: 74 06                            je 0x616578
00616572: 48 8b 01                         mov rax, qword ptr [rcx]
00616575: ff 50 40                         call qword ptr [rax + 0x40]
00616578: 48 8b 96 00 0d 00 00             mov rdx, qword ptr [rsi + 0xd00]
0061657f: 48 8b 8e 08 0d 00 00             mov rcx, qword ptr [rsi + 0xd08]
00616586: 48 c7 86 00 0d 00 00 00 00 00 00 mov qword ptr [rsi + 0xd00], 0
00616591: 48 c7 86 10 0d 00 00 00 00 00 00 mov qword ptr [rsi + 0xd10], 0
0061659c: 48 85 d2                         test rdx, rdx
0061659f: 74 06                            je 0x6165a7
006165a1: 48 8b 01                         mov rax, qword ptr [rcx]
006165a4: ff 50 40                         call qword ptr [rax + 0x40]
006165a7: 48 8b 96 18 0d 00 00             mov rdx, qword ptr [rsi + 0xd18]
006165ae: 48 8b 8e 20 0d 00 00             mov rcx, qword ptr [rsi + 0xd20]
006165b5: 48 c7 86 18 0d 00 00 00 00 00 00 mov qword ptr [rsi + 0xd18], 0
006165c0: 48 c7 86 28 0d 00 00 00 00 00 00 mov qword ptr [rsi + 0xd28], 0
006165cb: 48 85 d2                         test rdx, rdx
006165ce: 74 06                            je 0x6165d6
006165d0: 48 8b 01                         mov rax, qword ptr [rcx]
006165d3: ff 50 40                         call qword ptr [rax + 0x40]
006165d6: f0 81 a6 90 00 00 00 f7 ff ff 7f lock and dword ptr [rsi + 0x90], 0x7ffffff7
006165e1: 8b 05 d9 04 a0 07                mov eax, dword ptr [rip + 0x7a004d9]
006165e7: 83 c0 fe                         add eax, -2
006165ea: 89 44 24 3c                      mov dword ptr [rsp + 0x3c], eax
006165ee: c7 44 24 38 00 00 00 00          mov dword ptr [rsp + 0x38], 0
006165f6: 48 c7 44 24 30 00 00 00 00       mov qword ptr [rsp + 0x30], 0
006165ff: 83 be 50 08 00 00 00             cmp dword ptr [rsi + 0x850], 0
00616606: 74 3d                            je 0x616645
00616608: 48 8d 8e 28 08 00 00             lea rcx, [rsi + 0x828]
0061660f: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616614: 48 89 f2                         mov rdx, rsi
00616617: e8 d4 95 93 02                   call 0x2f4fbf0
0061661c: 8b 44 24 3c                      mov eax, dword ptr [rsp + 0x3c]
00616620: 89 86 54 08 00 00                mov dword ptr [rsi + 0x854], eax
00616626: 8b 44 24 38                      mov eax, dword ptr [rsp + 0x38]
0061662a: 89 86 50 08 00 00                mov dword ptr [rsi + 0x850], eax
00616630: 48 8b 44 24 30                   mov rax, qword ptr [rsp + 0x30]
00616635: 48 89 86 48 08 00 00             mov qword ptr [rsi + 0x848], rax
0061663c: 8b 05 7e 04 a0 07                mov eax, dword ptr [rip + 0x7a0047e]
00616642: 83 c0 fe                         add eax, -2
00616645: 89 44 24 3c                      mov dword ptr [rsp + 0x3c], eax
00616649: c7 44 24 38 00 00 00 00          mov dword ptr [rsp + 0x38], 0
00616651: 48 c7 44 24 30 00 00 00 00       mov qword ptr [rsp + 0x30], 0
0061665a: 83 be 80 08 00 00 00             cmp dword ptr [rsi + 0x880], 0
00616661: 74 3d                            je 0x6166a0
00616663: 48 8d 8e 58 08 00 00             lea rcx, [rsi + 0x858]
0061666a: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
0061666f: 48 89 f2                         mov rdx, rsi
00616672: e8 79 95 93 02                   call 0x2f4fbf0
00616677: 8b 44 24 3c                      mov eax, dword ptr [rsp + 0x3c]
0061667b: 89 86 84 08 00 00                mov dword ptr [rsi + 0x884], eax
00616681: 8b 44 24 38                      mov eax, dword ptr [rsp + 0x38]
00616685: 89 86 80 08 00 00                mov dword ptr [rsi + 0x880], eax
0061668b: 48 8b 44 24 30                   mov rax, qword ptr [rsp + 0x30]
00616690: 48 89 86 78 08 00 00             mov qword ptr [rsi + 0x878], rax
00616697: 8b 05 23 04 a0 07                mov eax, dword ptr [rip + 0x7a00423]
0061669d: 83 c0 fe                         add eax, -2
006166a0: 89 44 24 3c                      mov dword ptr [rsp + 0x3c], eax
006166a4: c7 44 24 38 00 00 00 00          mov dword ptr [rsp + 0x38], 0
006166ac: 48 c7 44 24 30 00 00 00 00       mov qword ptr [rsp + 0x30], 0
006166b5: 83 be c0 08 00 00 00             cmp dword ptr [rsi + 0x8c0], 0
006166bc: 74 3d                            je 0x6166fb
006166be: 48 8d 8e 98 08 00 00             lea rcx, [rsi + 0x898]
006166c5: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
006166ca: 48 89 f2                         mov rdx, rsi
006166cd: e8 1e 95 93 02                   call 0x2f4fbf0
006166d2: 8b 44 24 3c                      mov eax, dword ptr [rsp + 0x3c]
006166d6: 89 86 c4 08 00 00                mov dword ptr [rsi + 0x8c4], eax
006166dc: 8b 44 24 38                      mov eax, dword ptr [rsp + 0x38]
006166e0: 89 86 c0 08 00 00                mov dword ptr [rsi + 0x8c0], eax
006166e6: 48 8b 44 24 30                   mov rax, qword ptr [rsp + 0x30]
006166eb: 48 89 86 b8 08 00 00             mov qword ptr [rsi + 0x8b8], rax
006166f2: 8b 05 c8 03 a0 07                mov eax, dword ptr [rip + 0x7a003c8]
006166f8: 83 c0 fe                         add eax, -2
006166fb: 89 44 24 3c                      mov dword ptr [rsp + 0x3c], eax
006166ff: c7 44 24 38 00 00 00 00          mov dword ptr [rsp + 0x38], 0
00616707: 48 c7 44 24 30 00 00 00 00       mov qword ptr [rsp + 0x30], 0
00616710: 83 be f0 08 00 00 00             cmp dword ptr [rsi + 0x8f0], 0
00616717: 74 3d                            je 0x616756
00616719: 48 8d 8e c8 08 00 00             lea rcx, [rsi + 0x8c8]
00616720: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616725: 48 89 f2                         mov rdx, rsi
00616728: e8 c3 94 93 02                   call 0x2f4fbf0
0061672d: 8b 44 24 3c                      mov eax, dword ptr [rsp + 0x3c]
00616731: 89 86 f4 08 00 00                mov dword ptr [rsi + 0x8f4], eax
00616737: 8b 44 24 38                      mov eax, dword ptr [rsp + 0x38]
0061673b: 89 86 f0 08 00 00                mov dword ptr [rsi + 0x8f0], eax
00616741: 48 8b 44 24 30                   mov rax, qword ptr [rsp + 0x30]
00616746: 48 89 86 e8 08 00 00             mov qword ptr [rsi + 0x8e8], rax
0061674d: 8b 05 6d 03 a0 07                mov eax, dword ptr [rip + 0x7a0036d]
00616753: 83 c0 fe                         add eax, -2
00616756: 89 44 24 3c                      mov dword ptr [rsp + 0x3c], eax
0061675a: c7 44 24 38 00 00 00 00          mov dword ptr [rsp + 0x38], 0
00616762: 48 c7 44 24 30 00 00 00 00       mov qword ptr [rsp + 0x30], 0
0061676b: 83 be 68 0b 00 00 00             cmp dword ptr [rsi + 0xb68], 0
00616772: 74 34                            je 0x6167a8
00616774: 48 8d 8e 40 0b 00 00             lea rcx, [rsi + 0xb40]
0061677b: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616780: 48 89 f2                         mov rdx, rsi
00616783: e8 68 94 93 02                   call 0x2f4fbf0
00616788: 8b 44 24 3c                      mov eax, dword ptr [rsp + 0x3c]
0061678c: 89 86 6c 0b 00 00                mov dword ptr [rsi + 0xb6c], eax
00616792: 8b 44 24 38                      mov eax, dword ptr [rsp + 0x38]
00616796: 89 86 68 0b 00 00                mov dword ptr [rsi + 0xb68], eax
0061679c: 48 8b 44 24 30                   mov rax, qword ptr [rsp + 0x30]
006167a1: 48 89 86 60 0b 00 00             mov qword ptr [rsi + 0xb60], rax
006167a8: c6 44 24 30 01                   mov byte ptr [rsp + 0x30], 1
006167ad: 80 be 90 0b 00 00 00             cmp byte ptr [rsi + 0xb90], 0
006167b4: 75 1f                            jne 0x6167d5
006167b6: 48 8d 8e 70 0b 00 00             lea rcx, [rsi + 0xb70]
006167bd: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
006167c2: 48 89 f2                         mov rdx, rsi
006167c5: e8 26 94 93 02                   call 0x2f4fbf0
006167ca: 0f b6 44 24 30                   movzx eax, byte ptr [rsp + 0x30]
006167cf: 88 86 90 0b 00 00                mov byte ptr [rsi + 0xb90], al
006167d5: 8b 05 e5 02 a0 07                mov eax, dword ptr [rip + 0x7a002e5]
006167db: 83 c0 fe                         add eax, -2
006167de: 89 86 94 08 00 00                mov dword ptr [rsi + 0x894], eax
006167e4: c7 86 90 08 00 00 00 00 00 00    mov dword ptr [rsi + 0x890], 0
006167ee: 48 c7 86 88 08 00 00 00 00 00 00 mov qword ptr [rsi + 0x888], 0
006167f9: 89 44 24 3c                      mov dword ptr [rsp + 0x3c], eax
006167fd: c7 44 24 38 00 00 00 00          mov dword ptr [rsp + 0x38], 0
00616805: 48 c7 44 24 30 00 00 00 00       mov qword ptr [rsp + 0x30], 0
0061680e: 83 be 70 06 00 00 00             cmp dword ptr [rsi + 0x670], 0
00616815: 74 34                            je 0x61684b
00616817: 48 8d 8e 48 06 00 00             lea rcx, [rsi + 0x648]
0061681e: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616823: 48 89 f2                         mov rdx, rsi
00616826: e8 c5 93 93 02                   call 0x2f4fbf0
0061682b: 8b 44 24 3c                      mov eax, dword ptr [rsp + 0x3c]
0061682f: 89 86 74 06 00 00                mov dword ptr [rsi + 0x674], eax
00616835: 8b 44 24 38                      mov eax, dword ptr [rsp + 0x38]
00616839: 89 86 70 06 00 00                mov dword ptr [rsi + 0x670], eax
0061683f: 48 8b 44 24 30                   mov rax, qword ptr [rsp + 0x30]
00616844: 48 89 86 68 06 00 00             mov qword ptr [rsi + 0x668], rax
0061684b: 66 c7 44 24 30 00 00             mov word ptr [rsp + 0x30], 0
00616852: 66 83 be d8 02 00 00 00          cmp word ptr [rsi + 0x2d8], 0
0061685a: 74 20                            je 0x61687c
0061685c: 48 8d 8e b8 02 00 00             lea rcx, [rsi + 0x2b8]
00616863: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616868: 48 89 f2                         mov rdx, rsi
0061686b: e8 80 93 93 02                   call 0x2f4fbf0
00616870: 0f b7 44 24 30                   movzx eax, word ptr [rsp + 0x30]
00616875: 66 89 86 d8 02 00 00             mov word ptr [rsi + 0x2d8], ax
0061687c: c7 44 24 30 00 00 00 00          mov dword ptr [rsp + 0x30], 0
00616884: 83 be f0 07 00 00 00             cmp dword ptr [rsi + 0x7f0], 0
0061688b: 74 1e                            je 0x6168ab
0061688d: 48 8d 8e d0 07 00 00             lea rcx, [rsi + 0x7d0]
00616894: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616899: 48 89 f2                         mov rdx, rsi
0061689c: e8 4f 93 93 02                   call 0x2f4fbf0
006168a1: 8b 44 24 30                      mov eax, dword ptr [rsp + 0x30]
006168a5: 89 86 f0 07 00 00                mov dword ptr [rsi + 0x7f0], eax
006168ab: 0f 57 f6                         xorps xmm6, xmm6
006168ae: 0f 11 b6 08 0a 00 00             movups xmmword ptr [rsi + 0xa08], xmm6
006168b5: 0f 11 b6 f8 09 00 00             movups xmmword ptr [rsi + 0x9f8], xmm6
006168bc: 0f 11 b6 e8 09 00 00             movups xmmword ptr [rsi + 0x9e8], xmm6
006168c3: 48 c7 86 16 0a 00 00 00 00 00 00 mov qword ptr [rsi + 0xa16], 0
006168ce: 48 8b 8e 88 07 00 00             mov rcx, qword ptr [rsi + 0x788]
006168d5: 44 8b 86 98 07 00 00             mov r8d, dword ptr [rsi + 0x798]
006168dc: 41 c1 e0 04                      shl r8d, 4
006168e0: 31 d2                            xor edx, edx
006168e2: e8 69 f3 59 06                   call 0x6bb5c50
006168e7: c7 86 48 0a 00 00 00 00 00 00    mov dword ptr [rsi + 0xa48], 0
006168f1: 66 c7 86 4c 0a 00 00 00 00       mov word ptr [rsi + 0xa4c], 0
006168fa: 0f 11 b6 f8 08 00 00             movups xmmword ptr [rsi + 0x8f8], xmm6
00616901: 0f 11 b6 08 09 00 00             movups xmmword ptr [rsi + 0x908], xmm6
00616908: 0f 11 b6 18 09 00 00             movups xmmword ptr [rsi + 0x918], xmm6
0061690f: 0f 11 b6 28 09 00 00             movups xmmword ptr [rsi + 0x928], xmm6
00616916: 0f 11 b6 38 09 00 00             movups xmmword ptr [rsi + 0x938], xmm6
0061691d: 0f 11 b6 48 09 00 00             movups xmmword ptr [rsi + 0x948], xmm6
00616924: 0f 11 b6 58 09 00 00             movups xmmword ptr [rsi + 0x958], xmm6
0061692b: 0f 11 b6 68 09 00 00             movups xmmword ptr [rsi + 0x968], xmm6
00616932: 0f 11 b6 78 09 00 00             movups xmmword ptr [rsi + 0x978], xmm6
00616939: 0f 11 b6 88 09 00 00             movups xmmword ptr [rsi + 0x988], xmm6
00616940: 0f 11 b6 98 09 00 00             movups xmmword ptr [rsi + 0x998], xmm6
00616947: 0f 11 b6 a8 09 00 00             movups xmmword ptr [rsi + 0x9a8], xmm6
0061694e: 48 c7 86 b8 09 00 00 00 00 00 00 mov qword ptr [rsi + 0x9b8], 0
00616959: c7 86 f4 0b 00 00 89 88 88 3d    mov dword ptr [rsi + 0xbf4], 0x3d888889
00616963: f0 81 a6 90 00 00 00 ff fe ff 7f lock and dword ptr [rsi + 0x90], 0x7ffffeff
0061696e: f0 81 a6 90 00 00 00 ff f7 ff 7f lock and dword ptr [rsi + 0x90], 0x7ffff7ff
00616979: f0 81 a6 90 00 00 00 ff 7f ff 7f lock and dword ptr [rsi + 0x90], 0x7fff7fff
00616984: 48 8b 05 55 87 a0 07             mov rax, qword ptr [rip + 0x7a08755]
0061698b: 48 85 c0                         test rax, rax
0061698e: 74 23                            je 0x6169b3
00616990: 80 78 60 01                      cmp byte ptr [rax + 0x60], 1
00616994: 75 1d                            jne 0x6169b3
00616996: 48 8d 8e b8 01 00 00             lea rcx, [rsi + 0x1b8]
0061699d: 4c 8d 86 d8 01 00 00             lea r8, [rsi + 0x1d8]
006169a4: 48 89 f2                         mov rdx, rsi
006169a7: e8 44 92 93 02                   call 0x2f4fbf0
006169ac: 80 a6 db 01 00 00 77             and byte ptr [rsi + 0x1db], 0x77
006169b3: c7 44 24 30 00 00 80 bf          mov dword ptr [rsp + 0x30], 0xbf800000
006169bb: f3 0f 10 35 a1 2b 5a 06          movss xmm6, dword ptr [rip + 0x65a2ba1]
006169c3: 0f 2e b6 a0 05 00 00             ucomiss xmm6, dword ptr [rsi + 0x5a0]
006169ca: 74 22                            je 0x6169ee
006169cc: 48 8d 8e 80 05 00 00             lea rcx, [rsi + 0x580]
006169d3: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
006169d8: 48 89 f2                         mov rdx, rsi
006169db: e8 10 92 93 02                   call 0x2f4fbf0
006169e0: f3 0f 10 44 24 30                movss xmm0, dword ptr [rsp + 0x30]
006169e6: f3 0f 11 86 a0 05 00 00          movss dword ptr [rsi + 0x5a0], xmm0
006169ee: 48 8b 05 0b 3f a3 07             mov rax, qword ptr [rip + 0x7a33f0b]
006169f5: f3 0f 10 80 18 1d 00 00          movss xmm0, dword ptr [rax + 0x1d18]
006169fd: f3 0f 11 44 24 30                movss dword ptr [rsp + 0x30], xmm0
00616a03: f3 0f 10 8e c8 05 00 00          movss xmm1, dword ptr [rsi + 0x5c8]
00616a0b: 0f 2e c8                         ucomiss xmm1, xmm0
00616a0e: 74 22                            je 0x616a32
00616a10: 48 8d 8e a8 05 00 00             lea rcx, [rsi + 0x5a8]
00616a17: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616a1c: 48 89 f2                         mov rdx, rsi
00616a1f: e8 cc 91 93 02                   call 0x2f4fbf0
00616a24: f3 0f 10 44 24 30                movss xmm0, dword ptr [rsp + 0x30]
00616a2a: f3 0f 11 86 c8 05 00 00          movss dword ptr [rsi + 0x5c8], xmm0
00616a32: c6 44 24 30 00                   mov byte ptr [rsp + 0x30], 0
00616a37: 80 be f0 05 00 00 00             cmp byte ptr [rsi + 0x5f0], 0
00616a3e: 74 1f                            je 0x616a5f
00616a40: 48 8d 8e d0 05 00 00             lea rcx, [rsi + 0x5d0]
00616a47: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616a4c: 48 89 f2                         mov rdx, rsi
00616a4f: e8 9c 91 93 02                   call 0x2f4fbf0
00616a54: 0f b6 44 24 30                   movzx eax, byte ptr [rsp + 0x30]
00616a59: 88 86 f0 05 00 00                mov byte ptr [rsi + 0x5f0], al
00616a5f: 48 8b 05 7a 86 a0 07             mov rax, qword ptr [rip + 0x7a0867a]
00616a66: 48 85 c0                         test rax, rax
00616a69: 74 3b                            je 0x616aa6
00616a6b: 80 78 60 01                      cmp byte ptr [rax + 0x60], 1
00616a6f: 75 35                            jne 0x616aa6
00616a71: f6 86 d8 01 00 00 80             test byte ptr [rsi + 0x1d8], 0x80
00616a78: 74 2c                            je 0x616aa6
00616a7a: 8b 86 80 07 00 00                mov eax, dword ptr [rsi + 0x780]
00616a80: 83 f8 03                         cmp eax, 3
00616a83: 74 10                            je 0x616a95
00616a85: 8b 86 90 00 00 00                mov eax, dword ptr [rsi + 0x90]
00616a8b: 48 89 f1                         mov rcx, rsi
00616a8e: b2 03                            mov dl, 3
00616a90: e8 8b 01 00 00                   call 0x616c20
00616a95: 4c 8d 05 fd b9 05 07             lea r8, [rip + 0x705b9fd]
00616a9c: 48 89 f1                         mov rcx, rsi
00616a9f: 31 d2                            xor edx, edx
00616aa1: e8 5a 89 ff ff                   call 0x60f400
00616aa6: c6 44 24 30 01                   mov byte ptr [rsp + 0x30], 1
00616aab: 80 be 40 06 00 00 01             cmp byte ptr [rsi + 0x640], 1
00616ab2: 74 1f                            je 0x616ad3
00616ab4: 48 8d 8e 20 06 00 00             lea rcx, [rsi + 0x620]
00616abb: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616ac0: 48 89 f2                         mov rdx, rsi
00616ac3: e8 28 91 93 02                   call 0x2f4fbf0
00616ac8: 0f b6 44 24 30                   movzx eax, byte ptr [rsp + 0x30]
00616acd: 88 86 40 06 00 00                mov byte ptr [rsi + 0x640], al
00616ad3: c7 44 24 30 00 00 00 00          mov dword ptr [rsp + 0x30], 0
00616adb: 83 be a0 04 00 00 00             cmp dword ptr [rsi + 0x4a0], 0
00616ae2: 74 1e                            je 0x616b02
00616ae4: 48 8d 8e 80 04 00 00             lea rcx, [rsi + 0x480]
00616aeb: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616af0: 48 89 f2                         mov rdx, rsi
00616af3: e8 f8 90 93 02                   call 0x2f4fbf0
00616af8: 8b 44 24 30                      mov eax, dword ptr [rsp + 0x30]
00616afc: 89 86 a0 04 00 00                mov dword ptr [rsi + 0x4a0], eax
00616b02: c7 44 24 30 00 00 00 00          mov dword ptr [rsp + 0x30], 0
00616b0a: 83 be d0 04 00 00 00             cmp dword ptr [rsi + 0x4d0], 0
00616b11: 74 1e                            je 0x616b31
00616b13: 48 8d 8e b0 04 00 00             lea rcx, [rsi + 0x4b0]
00616b1a: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616b1f: 48 89 f2                         mov rdx, rsi
00616b22: e8 c9 90 93 02                   call 0x2f4fbf0
00616b27: 8b 44 24 30                      mov eax, dword ptr [rsp + 0x30]
00616b2b: 89 86 d0 04 00 00                mov dword ptr [rsi + 0x4d0], eax
00616b31: c7 44 24 30 00 00 00 00          mov dword ptr [rsp + 0x30], 0
00616b39: 83 be 20 05 00 00 00             cmp dword ptr [rsi + 0x520], 0
00616b40: 74 1e                            je 0x616b60
00616b42: 48 8d 8e 00 05 00 00             lea rcx, [rsi + 0x500]
00616b49: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616b4e: 48 89 f2                         mov rdx, rsi
00616b51: e8 9a 90 93 02                   call 0x2f4fbf0
00616b56: 8b 44 24 30                      mov eax, dword ptr [rsp + 0x30]
00616b5a: 89 86 20 05 00 00                mov dword ptr [rsi + 0x520], eax
00616b60: c7 44 24 30 ff ff ff ff          mov dword ptr [rsp + 0x30], 0xffffffff
00616b68: 83 be f8 04 00 00 ff             cmp dword ptr [rsi + 0x4f8], -1
00616b6f: 74 1e                            je 0x616b8f
00616b71: 48 8d 8e d8 04 00 00             lea rcx, [rsi + 0x4d8]
00616b78: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616b7d: 48 89 f2                         mov rdx, rsi
00616b80: e8 6b 90 93 02                   call 0x2f4fbf0
00616b85: 8b 44 24 30                      mov eax, dword ptr [rsp + 0x30]
00616b89: 89 86 f8 04 00 00                mov dword ptr [rsi + 0x4f8], eax
00616b8f: c7 44 24 30 ff ff ff ff          mov dword ptr [rsp + 0x30], 0xffffffff
00616b97: 83 be 48 05 00 00 ff             cmp dword ptr [rsi + 0x548], -1
00616b9e: 74 1e                            je 0x616bbe
00616ba0: 48 8d 8e 28 05 00 00             lea rcx, [rsi + 0x528]
00616ba7: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616bac: 48 89 f2                         mov rdx, rsi
00616baf: e8 3c 90 93 02                   call 0x2f4fbf0
00616bb4: 8b 44 24 30                      mov eax, dword ptr [rsp + 0x30]
00616bb8: 89 86 48 05 00 00                mov dword ptr [rsi + 0x548], eax
00616bbe: c7 44 24 30 00 00 80 bf          mov dword ptr [rsp + 0x30], 0xbf800000
00616bc6: 0f 2e b6 18 06 00 00             ucomiss xmm6, dword ptr [rsi + 0x618]
00616bcd: 74 22                            je 0x616bf1
00616bcf: 48 8d 8e f8 05 00 00             lea rcx, [rsi + 0x5f8]
00616bd6: 4c 8d 44 24 30                   lea r8, [rsp + 0x30]
00616bdb: 48 89 f2                         mov rdx, rsi
00616bde: e8 0d 90 93 02                   call 0x2f4fbf0
00616be3: f3 0f 10 44 24 30                movss xmm0, dword ptr [rsp + 0x30]
00616be9: f3 0f 11 86 18 06 00 00          movss dword ptr [rsi + 0x618], xmm0
00616bf1: 48 c7 86 78 05 00 00 ff ff ff ff mov qword ptr [rsi + 0x578], 0xffffffffffffffff
00616bfc: 0f 28 b4 24 80 00 00 00          movaps xmm6, xmmword ptr [rsp + 0x80]
00616c04: 48 81 c4 98 00 00 00             add rsp, 0x98
00616c0b: 5b                               pop rbx
00616c0c: 5d                               pop rbp
00616c0d: 5f                               pop rdi
00616c0e: 5e                               pop rsi
00616c0f: 41 5c                            pop r12
00616c11: 41 5d                            pop r13
00616c13: 41 5e                            pop r14
00616c15: 41 5f                            pop r15
00616c17: c3                               ret 
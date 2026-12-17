03521ac0: 41 57                            push r15
03521ac2: 41 56                            push r14
03521ac4: 41 54                            push r12
03521ac6: 56                               push rsi
03521ac7: 57                               push rdi
03521ac8: 55                               push rbp
03521ac9: 53                               push rbx
03521aca: 48 81 ec 30 02 00 00             sub rsp, 0x230
03521ad1: 44 0f 29 bc 24 20 02 00 00       movaps xmmword ptr [rsp + 0x220], xmm15
03521ada: 44 0f 29 b4 24 10 02 00 00       movaps xmmword ptr [rsp + 0x210], xmm14
03521ae3: 44 0f 29 ac 24 00 02 00 00       movaps xmmword ptr [rsp + 0x200], xmm13
03521aec: 44 0f 29 a4 24 f0 01 00 00       movaps xmmword ptr [rsp + 0x1f0], xmm12
03521af5: 44 0f 29 9c 24 e0 01 00 00       movaps xmmword ptr [rsp + 0x1e0], xmm11
03521afe: 44 0f 29 94 24 d0 01 00 00       movaps xmmword ptr [rsp + 0x1d0], xmm10
03521b07: 44 0f 29 8c 24 c0 01 00 00       movaps xmmword ptr [rsp + 0x1c0], xmm9
03521b10: 44 0f 29 84 24 b0 01 00 00       movaps xmmword ptr [rsp + 0x1b0], xmm8
03521b19: 0f 29 bc 24 a0 01 00 00          movaps xmmword ptr [rsp + 0x1a0], xmm7
03521b21: 0f 29 b4 24 90 01 00 00          movaps xmmword ptr [rsp + 0x190], xmm6
03521b29: 4c 89 c3                         mov rbx, r8
03521b2c: 48 89 cf                         mov rdi, rcx
03521b2f: 48 8b b4 24 90 02 00 00          mov rsi, qword ptr [rsp + 0x290]
03521b37: f3 0f 10 46 60                   movss xmm0, dword ptr [rsi + 0x60]
03521b3c: f3 0f 10 59 2c                   movss xmm3, dword ptr [rcx + 0x2c]
03521b41: 0f 2e c3                         ucomiss xmm0, xmm3
03521b44: 0f 83 b5 00 00 00                jae 0x3521bff
03521b4a: f3 0f 11 44 24 34                movss dword ptr [rsp + 0x34], xmm0
03521b50: 48 8b 47 20                      mov rax, qword ptr [rdi + 0x20]
03521b54: 48 89 84 24 d0 00 00 00          mov qword ptr [rsp + 0xd0], rax
03521b5c: 0f 10 07                         movups xmm0, xmmword ptr [rdi]
03521b5f: 0f 10 4f 10                      movups xmm1, xmmword ptr [rdi + 0x10]
03521b63: 0f 29 8c 24 c0 00 00 00          movaps xmmword ptr [rsp + 0xc0], xmm1
03521b6b: 0f 29 84 24 b0 00 00 00          movaps xmmword ptr [rsp + 0xb0], xmm0
03521b73: 0f b6 2d 0f cf c7 04             movzx ebp, byte ptr [rip + 0x4c7cf0f]
03521b7a: f3 0f 10 56 04                   movss xmm2, dword ptr [rsi + 4]
03521b7f: 40 84 ed                         test bpl, bpl
03521b82: f3 0f 11 5c 24 70                movss dword ptr [rsp + 0x70], xmm3
03521b88: 0f 84 c4 01 00 00                je 0x3521d52
03521b8e: f3 0f 5c 56 6c                   subss xmm2, dword ptr [rsi + 0x6c]
03521b93: f3 0f 11 56 04                   movss dword ptr [rsi + 4], xmm2
03521b98: f3 0f 10 5e 08                   movss xmm3, dword ptr [rsi + 8]
03521b9d: f3 0f 10 46 14                   movss xmm0, dword ptr [rsi + 0x14]
03521ba2: f3 0f 5c 5e 70                   subss xmm3, dword ptr [rsi + 0x70]
03521ba7: f3 0f 11 5e 08                   movss dword ptr [rsi + 8], xmm3
03521bac: f3 0f 5c 46 74                   subss xmm0, dword ptr [rsi + 0x74]
03521bb1: f3 0f 11 46 14                   movss dword ptr [rsi + 0x14], xmm0
03521bb6: f3 0f 10 84 24 b4 00 00 00       movss xmm0, dword ptr [rsp + 0xb4]
03521bbf: f3 0f 10 8c 24 b8 00 00 00       movss xmm1, dword ptr [rsp + 0xb8]
03521bc8: f3 0f 5c 02                      subss xmm0, dword ptr [rdx]
03521bcc: f3 0f 11 84 24 b4 00 00 00       movss dword ptr [rsp + 0xb4], xmm0
03521bd5: f3 0f 5c 4a 04                   subss xmm1, dword ptr [rdx + 4]
03521bda: f3 0f 11 8c 24 b8 00 00 00       movss dword ptr [rsp + 0xb8], xmm1
03521be3: f3 0f 10 84 24 c4 00 00 00       movss xmm0, dword ptr [rsp + 0xc4]
03521bec: f3 0f 5c 42 08                   subss xmm0, dword ptr [rdx + 8]
03521bf1: f3 0f 11 84 24 c4 00 00 00       movss dword ptr [rsp + 0xc4], xmm0
03521bfa: e9 58 01 00 00                   jmp 0x3521d57
03521bff: 48 8b 47 20                      mov rax, qword ptr [rdi + 0x20]
03521c03: 48 89 46 20                      mov qword ptr [rsi + 0x20], rax
03521c07: 0f 10 07                         movups xmm0, xmmword ptr [rdi]
03521c0a: 0f 10 4f 10                      movups xmm1, xmmword ptr [rdi + 0x10]
03521c0e: 0f 11 4e 10                      movups xmmword ptr [rsi + 0x10], xmm1
03521c12: 0f 11 06                         movups xmmword ptr [rsi], xmm0
03521c15: 48 8b 02                         mov rax, qword ptr [rdx]
03521c18: 48 89 46 6c                      mov qword ptr [rsi + 0x6c], rax
03521c1c: 8b 42 08                         mov eax, dword ptr [rdx + 8]
03521c1f: 89 46 74                         mov dword ptr [rsi + 0x74], eax
03521c22: f3 0f 10 47 2c                   movss xmm0, dword ptr [rdi + 0x2c]
03521c27: f3 0f 11 46 60                   movss dword ptr [rsi + 0x60], xmm0
03521c2c: 0f 10 03                         movups xmm0, xmmword ptr [rbx]
03521c2f: 0f 10 4b 10                      movups xmm1, xmmword ptr [rbx + 0x10]
03521c33: 0f 11 4e 48                      movups xmmword ptr [rsi + 0x48], xmm1
03521c37: 48 8b 43 20                      mov rax, qword ptr [rbx + 0x20]
03521c3b: 48 89 46 58                      mov qword ptr [rsi + 0x58], rax
03521c3f: 0f 11 46 38                      movups xmmword ptr [rsi + 0x38], xmm0
03521c43: 4c 8d 84 24 b0 00 00 00          lea r8, [rsp + 0xb0]
03521c4b: 4c 8d 8c 24 a4 00 00 00          lea r9, [rsp + 0xa4]
03521c53: 48 89 d9                         mov rcx, rbx
03521c56: 48 89 fa                         mov rdx, rdi
03521c59: e8 62 07 ff ff                   call 0x35123c0
03521c5e: f3 0f 10 84 24 b8 00 00 00       movss xmm0, dword ptr [rsp + 0xb8]
03521c67: f3 0f 5c 43 08                   subss xmm0, dword ptr [rbx + 8]
03521c6c: f3 0f 10 8c 24 b4 00 00 00       movss xmm1, dword ptr [rsp + 0xb4]
03521c75: f3 0f 5c 4b 04                   subss xmm1, dword ptr [rbx + 4]
03521c7a: f3 0f 10 94 24 b0 00 00 00       movss xmm2, dword ptr [rsp + 0xb0]
03521c83: f3 0f 5c 13                      subss xmm2, dword ptr [rbx]
03521c87: 0f 28 da                         movaps xmm3, xmm2
03521c8a: f3 0f 59 da                      mulss xmm3, xmm2
03521c8e: 0f 28 e1                         movaps xmm4, xmm1
03521c91: f3 0f 59 e1                      mulss xmm4, xmm1
03521c95: 0f 28 e8                         movaps xmm5, xmm0
03521c98: f3 0f 59 e8                      mulss xmm5, xmm0
03521c9c: f3 0f 58 ec                      addss xmm5, xmm4
03521ca0: f3 0f 58 eb                      addss xmm5, xmm3
03521ca4: 0f 57 e4                         xorps xmm4, xmm4
03521ca7: f3 0f 51 e5                      sqrtss xmm4, xmm5
03521cab: 0f 57 db                         xorps xmm3, xmm3
03521cae: 0f 2e 25 7b 8c d0 03             ucomiss xmm4, dword ptr [rip + 0x3d08c7b]
03521cb5: 76 0c                            jbe 0x3521cc3
03521cb7: f3 0f 10 1d 9d 78 69 03          movss xmm3, dword ptr [rip + 0x369789d]
03521cbf: f3 0f 5e dc                      divss xmm3, xmm4
03521cc3: f3 0f 59 c3                      mulss xmm0, xmm3
03521cc7: f3 0f 59 cb                      mulss xmm1, xmm3
03521ccb: f3 0f 59 d3                      mulss xmm2, xmm3
03521ccf: f3 0f 10 5b 1c                   movss xmm3, dword ptr [rbx + 0x1c]
03521cd4: f3 0f 59 da                      mulss xmm3, xmm2
03521cd8: f3 0f 10 63 20                   movss xmm4, dword ptr [rbx + 0x20]
03521cdd: f3 0f 59 e1                      mulss xmm4, xmm1
03521ce1: f3 0f 10 6b 24                   movss xmm5, dword ptr [rbx + 0x24]
03521ce6: f3 0f 59 e8                      mulss xmm5, xmm0
03521cea: f3 0f 5c 67 18                   subss xmm4, dword ptr [rdi + 0x18]
03521cef: f3 0f 58 eb                      addss xmm5, xmm3
03521cf3: f3 0f 58 e5                      addss xmm4, xmm5
03521cf7: f3 0f 59 c4                      mulss xmm0, xmm4
03521cfb: f3 0f 59 cc                      mulss xmm1, xmm4
03521cff: f3 0f 59 e2                      mulss xmm4, xmm2
03521d03: f3 0f 11 64 24 64                movss dword ptr [rsp + 0x64], xmm4
03521d09: f3 0f 11 4c 24 68                movss dword ptr [rsp + 0x68], xmm1
03521d0f: f3 0f 11 44 24 6c                movss dword ptr [rsp + 0x6c], xmm0
03521d15: 48 8d 4c 24 64                   lea rcx, [rsp + 0x64]
03521d1a: 0f 57 c9                         xorps xmm1, xmm1
03521d1d: 49 89 f0                         mov r8, rsi
03521d20: e8 cb 35 01 00                   call 0x35352f0
03521d25: c7 46 64 00 00 00 00             mov dword ptr [rsi + 0x64], 0
03521d2c: 8b 47 28                         mov eax, dword ptr [rdi + 0x28]
03521d2f: 89 46 28                         mov dword ptr [rsi + 0x28], eax
03521d32: 0f b6 47 30                      movzx eax, byte ptr [rdi + 0x30]
03521d36: 88 46 30                         mov byte ptr [rsi + 0x30], al
03521d39: f3 0f 10 47 2c                   movss xmm0, dword ptr [rdi + 0x2c]
03521d3e: f3 0f 11 46 2c                   movss dword ptr [rsi + 0x2c], xmm0
03521d43: f3 0f 10 07                      movss xmm0, dword ptr [rdi]
03521d47: f3 0f 11 06                      movss dword ptr [rsi], xmm0
03521d4b: b0 01                            mov al, 1
03521d4d: e9 22 0d 00 00                   jmp 0x3522a74
03521d52: f3 0f 10 5e 08                   movss xmm3, dword ptr [rsi + 8]
03521d57: 4d 89 cf                         mov r15, r9
03521d5a: 49 89 d6                         mov r14, rdx
03521d5d: 0f 29 94 24 80 01 00 00          movaps xmmword ptr [rsp + 0x180], xmm2
03521d65: 0f 28 c2                         movaps xmm0, xmm2
03521d68: 0f 29 9c 24 70 01 00 00          movaps xmmword ptr [rsp + 0x170], xmm3
03521d70: 66 0f 3a 21 c3 1c                insertps xmm0, xmm3, 0x1c
03521d76: 0f 28 0d 23 a9 d0 03             movaps xmm1, xmmword ptr [rip + 0x3d0a923]
03521d7d: 0f 28 d0                         movaps xmm2, xmm0
03521d80: 0f 59 d1                         mulps xmm2, xmm1
03521d83: 0f 28 1d 86 77 69 03             movaps xmm3, xmmword ptr [rip + 0x3697786]
03521d8a: 0f 54 da                         andps xmm3, xmm2
03521d8d: 0f 56 d9                         orps xmm3, xmm1
03521d90: 0f 59 05 c9 aa d0 03             mulps xmm0, xmmword ptr [rip + 0x3d0aac9]
03521d97: 0f 58 c3                         addps xmm0, xmm3
03521d9a: f3 0f 5b d8                      cvttps2dq xmm3, xmm0
03521d9e: 0f 5b c3                         cvtdq2ps xmm0, xmm3
03521da1: 0f 28 0d c8 aa d0 03             movaps xmm1, xmmword ptr [rip + 0x3d0aac8]
03521da8: 0f 59 c8                         mulps xmm1, xmm0
03521dab: 0f 58 ca                         addps xmm1, xmm2
03521dae: 0f 28 15 cb aa d0 03             movaps xmm2, xmmword ptr [rip + 0x3d0aacb]
03521db5: 0f 59 d0                         mulps xmm2, xmm0
03521db8: 0f 59 05 d1 aa d0 03             mulps xmm0, xmmword ptr [rip + 0x3d0aad1]
03521dbf: 0f 58 d1                         addps xmm2, xmm1
03521dc2: 0f 58 c2                         addps xmm0, xmm2
03521dc5: 0f 28 d0                         movaps xmm2, xmm0
03521dc8: 0f 59 d0                         mulps xmm2, xmm0
03521dcb: 0f 28 0d ce aa d0 03             movaps xmm1, xmmword ptr [rip + 0x3d0aace]
03521dd2: 0f 59 ca                         mulps xmm1, xmm2
03521dd5: 0f 58 0d 24 a9 d0 03             addps xmm1, xmmword ptr [rip + 0x3d0a924]
03521ddc: 0f 59 ca                         mulps xmm1, xmm2
03521ddf: 0f 58 0d 2a a9 d0 03             addps xmm1, xmmword ptr [rip + 0x3d0a92a]
03521de6: 0f 59 ca                         mulps xmm1, xmm2
03521de9: 0f 28 25 c0 aa d0 03             movaps xmm4, xmmword ptr [rip + 0x3d0aac0]
03521df0: 0f 59 e2                         mulps xmm4, xmm2
03521df3: 0f 58 25 46 a9 d0 03             addps xmm4, xmmword ptr [rip + 0x3d0a946]
03521dfa: 0f 59 e2                         mulps xmm4, xmm2
03521dfd: 0f 58 0d 1c a9 d0 03             addps xmm1, xmmword ptr [rip + 0x3d0a91c]
03521e04: 0f 58 25 45 a9 d0 03             addps xmm4, xmmword ptr [rip + 0x3d0a945]
03521e0b: 0f 59 d0                         mulps xmm2, xmm0
03521e0e: 0f 59 e2                         mulps xmm4, xmm2
03521e11: 0f 58 e0                         addps xmm4, xmm0
03521e14: 0f 28 c3                         movaps xmm0, xmm3
03521e17: 66 0f 72 f0 1f                   pslld xmm0, 0x1f
03521e1c: 66 0f 72 f3 1e                   pslld xmm3, 0x1e
03521e21: 66 0f db 1d e7 76 69 03          pand xmm3, xmmword ptr [rip + 0x36976e7]
03521e29: 0f 28 d4                         movaps xmm2, xmm4
03521e2c: 66 0f 38 14 d1                   blendvps xmm2, xmm1, xmm0
03521e31: 0f 57 d3                         xorps xmm2, xmm3
03521e34: 66 0f 38 14 cc                   blendvps xmm1, xmm4, xmm0
03521e39: 66 0f ef d8                      pxor xmm3, xmm0
03521e3d: 66 0f ef d9                      pxor xmm3, xmm1
03521e41: 66 0f 70 c3 aa                   pshufd xmm0, xmm3, 0xaa
03521e46: 0f 28 ca                         movaps xmm1, xmm2
03521e49: 0f 14 cb                         unpcklps xmm1, xmm3
03521e4c: 66 0f 70 c9 ee                   pshufd xmm1, xmm1, 0xee
03521e51: 0f 28 ea                         movaps xmm5, xmm2
03521e54: 0f c6 eb 00                      shufps xmm5, xmm3, 0
03521e58: 0f 59 e8                         mulps xmm5, xmm0
03521e5b: 0f 59 e9                         mulps xmm5, xmm1
03521e5e: 66 0f 70 c2 aa                   pshufd xmm0, xmm2, 0xaa
03521e63: 66 0f 6f cb                      movdqa xmm1, xmm3
03521e67: 66 0f 62 ca                      punpckldq xmm1, xmm2
03521e6b: 66 0f 70 c9 ee                   pshufd xmm1, xmm1, 0xee
03521e70: 0f c6 da 00                      shufps xmm3, xmm2, 0
03521e74: 0f 59 d8                         mulps xmm3, xmm0
03521e77: 0f 59 d9                         mulps xmm3, xmm1
03521e7a: 0f 28 e5                         movaps xmm4, xmm5
03521e7d: 0f 5c e3                         subps xmm4, xmm3
03521e80: 0f 58 dd                         addps xmm3, xmm5
03521e83: f3 0f 10 6e 50                   movss xmm5, dword ptr [rsi + 0x50]
03521e88: 0f 28 f4                         movaps xmm6, xmm4
03521e8b: 0f c6 f4 ff                      shufps xmm6, xmm4, 0xff
03521e8f: 0f 28 d6                         movaps xmm2, xmm6
03521e92: f3 0f 59 d5                      mulss xmm2, xmm5
03521e96: f3 44 0f 10 46 44                movss xmm8, dword ptr [rsi + 0x44]
03521e9c: f3 44 0f 10 4e 48                movss xmm9, dword ptr [rsi + 0x48]
03521ea2: f3 44 0f 16 d3                   movshdup xmm10, xmm3
03521ea7: f3 0f 10 46 4c                   movss xmm0, dword ptr [rsi + 0x4c]
03521eac: 0f 12 e4                         movhlps xmm4, xmm4
03521eaf: 44 0f 28 db                      movaps xmm11, xmm3
03521eb3: f3 45 0f 59 d8                   mulss xmm11, xmm8
03521eb8: 44 0f 28 e4                      movaps xmm12, xmm4
03521ebc: f3 44 0f 59 e0                   mulss xmm12, xmm0
03521ec1: 44 0f 28 ee                      movaps xmm13, xmm6
03521ec5: f3 44 0f 59 e8                   mulss xmm13, xmm0
03521eca: 41 0f 28 fa                      movaps xmm7, xmm10
03521ece: 45 0f 28 f2                      movaps xmm14, xmm10
03521ed2: 0f 28 cb                         movaps xmm1, xmm3
03521ed5: f3 0f 59 c8                      mulss xmm1, xmm0
03521ed9: f3 41 0f 59 c2                   mulss xmm0, xmm10
03521ede: f3 45 0f 59 d1                   mulss xmm10, xmm9
03521ee3: f3 45 0f 58 d3                   addss xmm10, xmm11
03521ee8: f3 45 0f 58 e2                   addss xmm12, xmm10
03521eed: f3 41 0f 5c d4                   subss xmm2, xmm12
03521ef2: 44 0f 28 d4                      movaps xmm10, xmm4
03521ef6: f3 44 0f 59 d5                   mulss xmm10, xmm5
03521efb: f3 45 0f 58 ea                   addss xmm13, xmm10
03521f00: f3 41 0f 59 f8                   mulss xmm7, xmm8
03521f05: f3 41 0f 58 fd                   addss xmm7, xmm13
03521f0a: 44 0f 28 d6                      movaps xmm10, xmm6
03521f0e: f3 45 0f 59 d1                   mulss xmm10, xmm9
03521f13: f3 41 0f 59 f0                   mulss xmm6, xmm8
03521f18: f3 44 0f 59 c4                   mulss xmm8, xmm4
03521f1d: f3 41 0f 59 e1                   mulss xmm4, xmm9
03521f22: f3 44 0f 59 cb                   mulss xmm9, xmm3
03521f27: f3 41 0f 5c f9                   subss xmm7, xmm9
03521f2c: f3 44 0f 59 f5                   mulss xmm14, xmm5
03521f31: f3 45 0f 58 d6                   addss xmm10, xmm14
03521f36: f3 41 0f 58 ca                   addss xmm1, xmm10
03521f3b: f3 41 0f 5c c8                   subss xmm1, xmm8
03521f40: f3 0f 59 dd                      mulss xmm3, xmm5
03521f44: f3 0f 58 de                      addss xmm3, xmm6
03521f48: f3 0f 58 e3                      addss xmm4, xmm3
03521f4c: f3 0f 5c e0                      subss xmm4, xmm0
03521f50: 0f 28 f7                         movaps xmm6, xmm7
03521f53: f3 0f 59 f4                      mulss xmm6, xmm4
03521f57: 0f 28 d9                         movaps xmm3, xmm1
03521f5a: f3 0f 59 da                      mulss xmm3, xmm2
03521f5e: 44 0f 28 ee                      movaps xmm13, xmm6
03521f62: f3 44 0f 5c eb                   subss xmm13, xmm3
03521f67: f3 45 0f 58 ed                   addss xmm13, xmm13
03521f6c: 44 0f 28 f1                      movaps xmm14, xmm1
03521f70: f3 44 0f 59 f4                   mulss xmm14, xmm4
03521f75: 44 0f 28 ff                      movaps xmm15, xmm7
03521f79: f3 44 0f 59 fa                   mulss xmm15, xmm2
03521f7e: 44 0f 29 74 24 40                movaps xmmword ptr [rsp + 0x40], xmm14
03521f84: f3 45 0f 58 f7                   addss xmm14, xmm15
03521f89: f3 45 0f 58 f6                   addss xmm14, xmm14
03521f8e: 0f 28 ec                         movaps xmm5, xmm4
03521f91: f3 0f 59 ec                      mulss xmm5, xmm4
03521f95: 44 0f 28 c2                      movaps xmm8, xmm2
03521f99: f3 44 0f 59 c2                   mulss xmm8, xmm2
03521f9e: 44 0f 28 e5                      movaps xmm12, xmm5
03521fa2: f3 45 0f 58 e0                   addss xmm12, xmm8
03521fa7: f3 45 0f 58 e4                   addss xmm12, xmm12
03521fac: f3 44 0f 58 25 af 75 69 03       addss xmm12, dword ptr [rip + 0x36975af]
03521fb5: 45 0f 28 cc                      movaps xmm9, xmm12
03521fb9: f3 45 0f 59 cc                   mulss xmm9, xmm12
03521fbe: 45 0f 28 d6                      movaps xmm10, xmm14
03521fc2: f3 45 0f 59 d6                   mulss xmm10, xmm14
03521fc7: 45 0f 28 dd                      movaps xmm11, xmm13
03521fcb: f3 45 0f 59 dd                   mulss xmm11, xmm13
03521fd0: f3 45 0f 58 da                   addss xmm11, xmm10
03521fd5: f3 45 0f 58 d9                   addss xmm11, xmm9
03521fda: 45 0f 57 d2                      xorps xmm10, xmm10
03521fde: f3 45 0f 51 d3                   sqrtss xmm10, xmm11
03521fe3: 44 0f 2e 15 45 89 d0 03          ucomiss xmm10, dword ptr [rip + 0x3d08945]
03521feb: 45 0f 57 c9                      xorps xmm9, xmm9
03521fef: 76 0e                            jbe 0x3521fff
03521ff1: f3 44 0f 10 0d 62 75 69 03       movss xmm9, dword ptr [rip + 0x3697562]
03521ffa: f3 45 0f 5e ca                   divss xmm9, xmm10
03521fff: f3 45 0f 59 e9                   mulss xmm13, xmm9
03522004: f3 45 0f 59 f1                   mulss xmm14, xmm9
03522009: f3 45 0f 59 e1                   mulss xmm12, xmm9
0352200e: 45 0f 28 d4                      movaps xmm10, xmm12
03522012: f3 44 0f 10 a6 80 00 00 00       movss xmm12, dword ptr [rsi + 0x80]
0352201b: f3 0f 58 f6                      addss xmm6, xmm6
0352201f: f3 0f 58 db                      addss xmm3, xmm3
03522023: 0f 28 c7                         movaps xmm0, xmm7
03522026: f3 0f 58 c7                      addss xmm0, xmm7
0352202a: f3 0f 59 c1                      mulss xmm0, xmm1
0352202e: f3 0f 58 e4                      addss xmm4, xmm4
03522032: f3 0f 59 d4                      mulss xmm2, xmm4
03522036: 44 0f 28 d8                      movaps xmm11, xmm0
0352203a: f3 44 0f 58 da                   addss xmm11, xmm2
0352203f: f3 0f 5c c2                      subss xmm0, xmm2
03522043: 0f 28 e6                         movaps xmm4, xmm6
03522046: f3 0f 5c e3                      subss xmm4, xmm3
0352204a: f3 41 0f 59 e4                   mulss xmm4, xmm12
0352204f: f3 0f 59 ff                      mulss xmm7, xmm7
03522053: f3 0f 58 ff                      addss xmm7, xmm7
03522057: f3 45 0f 58 c0                   addss xmm8, xmm8
0352205c: f3 44 0f 58 05 ff 74 69 03       addss xmm8, dword ptr [rip + 0x36974ff]
03522065: f3 41 0f 58 f8                   addss xmm7, xmm8
0352206a: 0f 28 54 24 40                   movaps xmm2, xmmword ptr [rsp + 0x40]
0352206f: f3 0f 58 d2                      addss xmm2, xmm2
03522073: f3 45 0f 58 ff                   addss xmm15, xmm15
03522078: f3 0f 59 c9                      mulss xmm1, xmm1
0352207c: f3 0f 58 c9                      addss xmm1, xmm1
03522080: f3 41 0f 58 c8                   addss xmm1, xmm8
03522085: f3 0f 58 ed                      addss xmm5, xmm5
03522089: f3 41 0f 58 e8                   addss xmm5, xmm8
0352208e: 44 0f 28 ca                      movaps xmm9, xmm2
03522092: f3 45 0f 58 cf                   addss xmm9, xmm15
03522097: f3 45 0f 59 cc                   mulss xmm9, xmm12
0352209c: f3 41 0f 59 ec                   mulss xmm5, xmm12
035220a1: f3 44 0f 10 46 14                movss xmm8, dword ptr [rsi + 0x14]
035220a7: f3 41 0f 5c d7                   subss xmm2, xmm15
035220ac: 44 0f 28 fa                      movaps xmm15, xmm2
035220b0: f3 0f 10 56 7c                   movss xmm2, dword ptr [rsi + 0x7c]
035220b5: f3 41 0f 59 d0                   mulss xmm2, xmm8
035220ba: f3 44 0f 59 da                   mulss xmm11, xmm2
035220bf: f3 0f 59 ca                      mulss xmm1, xmm2
035220c3: f3 44 0f 59 fa                   mulss xmm15, xmm2
035220c8: f3 0f 58 de                      addss xmm3, xmm6
035220cc: 0f 28 15 3d 74 69 03             movaps xmm2, xmmword ptr [rip + 0x369743d]
035220d3: 44 0f 29 84 24 20 01 00 00       movaps xmmword ptr [rsp + 0x120], xmm8
035220dc: 41 0f 57 d0                      xorps xmm2, xmm8
035220e0: f3 0f 59 56 78                   mulss xmm2, dword ptr [rsi + 0x78]
035220e5: f3 0f 59 fa                      mulss xmm7, xmm2
035220e9: f3 0f 59 c2                      mulss xmm0, xmm2
035220ed: f3 0f 59 da                      mulss xmm3, xmm2
035220f1: f3 0f 10 56 5c                   movss xmm2, dword ptr [rsi + 0x5c]
035220f6: f3 44 0f 58 da                   addss xmm11, xmm2
035220fb: f3 44 0f 58 dc                   addss xmm11, xmm4
03522100: f3 44 0f 58 df                   addss xmm11, xmm7
03522105: f3 0f 10 7e 58                   movss xmm7, dword ptr [rsi + 0x58]
0352210a: f3 44 0f 58 cf                   addss xmm9, xmm7
0352210f: f3 44 0f 58 c8                   addss xmm9, xmm0
03522114: f3 44 0f 58 c9                   addss xmm9, xmm1
03522119: f3 0f 10 4e 54                   movss xmm1, dword ptr [rsi + 0x54]
0352211e: f3 44 0f 58 f9                   addss xmm15, xmm1
03522123: f3 44 0f 58 fb                   addss xmm15, xmm3
03522128: f3 44 0f 58 fd                   addss xmm15, xmm5
0352212d: 41 0f 28 da                      movaps xmm3, xmm10
03522131: f3 41 0f 59 df                   mulss xmm3, xmm15
03522136: 41 0f 28 e6                      movaps xmm4, xmm14
0352213a: f3 41 0f 59 e1                   mulss xmm4, xmm9
0352213f: f3 0f 58 e3                      addss xmm4, xmm3
03522143: 45 0f 28 e5                      movaps xmm12, xmm13
03522147: f3 45 0f 59 e3                   mulss xmm12, xmm11
0352214c: f3 44 0f 58 e4                   addss xmm12, xmm4
03522151: 41 0f 28 dc                      movaps xmm3, xmm12
03522155: f3 41 0f 59 dd                   mulss xmm3, xmm13
0352215a: f3 44 0f 5c db                   subss xmm11, xmm3
0352215f: 41 0f 28 f3                      movaps xmm6, xmm11
03522163: 41 0f 28 dc                      movaps xmm3, xmm12
03522167: f3 41 0f 59 de                   mulss xmm3, xmm14
0352216c: f3 44 0f 5c cb                   subss xmm9, xmm3
03522171: 41 0f 28 dc                      movaps xmm3, xmm12
03522175: f3 41 0f 59 da                   mulss xmm3, xmm10
0352217a: f3 44 0f 5c fb                   subss xmm15, xmm3
0352217f: 44 0f 29 b4 24 f0 00 00 00       movaps xmmword ptr [rsp + 0xf0], xmm14
03522188: f3 41 0f 59 fe                   mulss xmm7, xmm14
0352218d: 44 0f 29 ac 24 00 01 00 00       movaps xmmword ptr [rsp + 0x100], xmm13
03522196: f3 41 0f 59 d5                   mulss xmm2, xmm13
0352219b: f3 0f 58 d7                      addss xmm2, xmm7
0352219f: 4c 8b a4 24 a8 02 00 00          mov r12, qword ptr [rsp + 0x2a8]
035221a7: 44 0f 29 94 24 10 01 00 00       movaps xmmword ptr [rsp + 0x110], xmm10
035221b0: f3 41 0f 59 ca                   mulss xmm1, xmm10
035221b5: f3 0f 58 d1                      addss xmm2, xmm1
035221b9: f3 44 0f 10 46 18                movss xmm8, dword ptr [rsi + 0x18]
035221bf: f3 44 0f 5c c2                   subss xmm8, xmm2
035221c4: f3 0f 10 86 84 00 00 00          movss xmm0, dword ptr [rsi + 0x84]
035221cc: f3 0f 11 44 24 40                movss dword ptr [rsp + 0x40], xmm0
035221d2: 48 8d 94 24 b0 00 00 00          lea rdx, [rsp + 0xb0]
035221da: 4c 8d 44 24 64                   lea r8, [rsp + 0x64]
035221df: 4c 8d 8c 24 a0 00 00 00          lea r9, [rsp + 0xa0]
035221e7: 48 89 d9                         mov rcx, rbx
035221ea: e8 d1 01 ff ff                   call 0x35123c0
035221ef: f3 0f 10 6c 24 70                movss xmm5, dword ptr [rsp + 0x70]
035221f5: 44 0f 28 dd                      movaps xmm11, xmm5
035221f9: f3 44 0f 5c 5e 2c                subss xmm11, dword ptr [rsi + 0x2c]
035221ff: 80 7e 68 01                      cmp byte ptr [rsi + 0x68], 1
03522203: 75 39                            jne 0x352223e
03522205: 80 3d 7c c8 c7 04 00             cmp byte ptr [rip + 0x4c7c87c], 0
0352220c: 75 30                            jne 0x352223e
0352220e: 0f 57 c0                         xorps xmm0, xmm0
03522211: 0f 29 84 24 40 01 00 00          movaps xmmword ptr [rsp + 0x140], xmm0
03522219: 0f 29 84 24 30 01 00 00          movaps xmmword ptr [rsp + 0x130], xmm0
03522221: 0f 28 84 24 20 01 00 00          movaps xmm0, xmmword ptr [rsp + 0x120]
03522229: 0f 29 84 24 80 00 00 00          movaps xmmword ptr [rsp + 0x80], xmm0
03522231: 0f 57 c0                         xorps xmm0, xmm0
03522234: 0f 29 84 24 50 01 00 00          movaps xmmword ptr [rsp + 0x150], xmm0
0352223c: eb 6d                            jmp 0x35222ab
0352223e: f3 0f 10 46 64                   movss xmm0, dword ptr [rsi + 0x64]
03522243: f3 44 0f 58 d8                   addss xmm11, xmm0
03522248: 0f 28 c8                         movaps xmm1, xmm0
0352224b: f3 41 0f 59 cc                   mulss xmm1, xmm12
03522250: 0f 28 94 24 20 01 00 00          movaps xmm2, xmmword ptr [rsp + 0x120]
03522258: f3 0f 5c d1                      subss xmm2, xmm1
0352225c: 0f 29 94 24 80 00 00 00          movaps xmmword ptr [rsp + 0x80], xmm2
03522264: 0f 28 0d a5 72 69 03             movaps xmm1, xmmword ptr [rip + 0x36972a5]
0352226b: 0f 28 de                         movaps xmm3, xmm6
0352226e: 0f 57 d9                         xorps xmm3, xmm1
03522271: 41 0f 28 d1                      movaps xmm2, xmm9
03522275: 0f 57 d1                         xorps xmm2, xmm1
03522278: 41 0f 57 cf                      xorps xmm1, xmm15
0352227c: f3 0f 59 d8                      mulss xmm3, xmm0
03522280: 0f 29 9c 24 30 01 00 00          movaps xmmword ptr [rsp + 0x130], xmm3
03522288: f3 0f 59 d0                      mulss xmm2, xmm0
0352228c: 0f 29 94 24 40 01 00 00          movaps xmmword ptr [rsp + 0x140], xmm2
03522294: f3 0f 59 c8                      mulss xmm1, xmm0
03522298: 0f 29 8c 24 50 01 00 00          movaps xmmword ptr [rsp + 0x150], xmm1
035222a0: f3 0f 59 44 24 40                mulss xmm0, dword ptr [rsp + 0x40]
035222a6: f3 44 0f 5c c0                   subss xmm8, xmm0
035222ab: 0f 29 b4 24 60 01 00 00          movaps xmmword ptr [rsp + 0x160], xmm6
035222b3: f3 44 0f 10 54 24 6c             movss xmm10, dword ptr [rsp + 0x6c]
035222ba: f3 0f 10 46 40                   movss xmm0, dword ptr [rsi + 0x40]
035222bf: f3 0f 11 44 24 58                movss dword ptr [rsp + 0x58], xmm0
035222c5: f3 0f 10 64 24 64                movss xmm4, dword ptr [rsp + 0x64]
035222cb: f3 44 0f 10 6c 24 68             movss xmm13, dword ptr [rsp + 0x68]
035222d2: f3 0f 10 46 38                   movss xmm0, dword ptr [rsi + 0x38]
035222d7: f3 0f 11 44 24 60                movss dword ptr [rsp + 0x60], xmm0
035222dd: f3 41 0f 10 7c 24 08             movss xmm7, dword ptr [r12 + 8]
035222e4: f3 41 0f 59 fb                   mulss xmm7, xmm11
035222e9: f3 0f 5d 3d 93 a4 d0 03          minss xmm7, dword ptr [rip + 0x3d0a493]
035222f1: f3 0f 10 46 3c                   movss xmm0, dword ptr [rsi + 0x3c]
035222f6: f3 0f 11 44 24 5c                movss dword ptr [rsp + 0x5c], xmm0
035222fc: 0f 57 c0                         xorps xmm0, xmm0
035222ff: f3 0f 10 35 55 72 69 03          movss xmm6, dword ptr [rip + 0x3697255]
03522307: 0f 2e f8                         ucomiss xmm7, xmm0
0352230a: 76 58                            jbe 0x3522364
0352230c: 0f 28 c6                         movaps xmm0, xmm6
0352230f: f3 41 0f 5c 04 24                subss xmm0, dword ptr [r12]
03522315: 0f 28 cf                         movaps xmm1, xmm7
03522318: 45 0f 28 f2                      movaps xmm14, xmm10
0352231c: 45 0f 28 d5                      movaps xmm10, xmm13
03522320: 44 0f 28 ec                      movaps xmm13, xmm4
03522324: e8 b7 90 68 03                   call 0x6bab3e0
03522329: 0f 28 ce                         movaps xmm1, xmm6
0352232c: f3 0f 5c c8                      subss xmm1, xmm0
03522330: f3 0f 11 4c 24 54                movss dword ptr [rsp + 0x54], xmm1
03522336: 0f 28 c6                         movaps xmm0, xmm6
03522339: f3 41 0f 5c 44 24 04             subss xmm0, dword ptr [r12 + 4]
03522340: f3 0f 59 ff                      mulss xmm7, xmm7
03522344: 0f 28 cf                         movaps xmm1, xmm7
03522347: e8 94 90 68 03                   call 0x6bab3e0
0352234c: 41 0f 28 e5                      movaps xmm4, xmm13
03522350: 45 0f 28 ea                      movaps xmm13, xmm10
03522354: 45 0f 28 d6                      movaps xmm10, xmm14
03522358: f3 0f 10 6c 24 70                movss xmm5, dword ptr [rsp + 0x70]
0352235e: f3 0f 5c f0                      subss xmm6, xmm0
03522362: eb 06                            jmp 0x352236a
03522364: f3 0f 11 74 24 54                movss dword ptr [rsp + 0x54], xmm6
0352236a: f3 0f 10 44 24 34                movss xmm0, dword ptr [rsp + 0x34]
03522370: f3 44 0f 10 76 64                movss xmm14, dword ptr [rsi + 0x64]
03522376: f3 41 0f 10 54 24 24             movss xmm2, dword ptr [r12 + 0x24]
0352237d: f3 41 0f 59 d6                   mulss xmm2, xmm14
03522382: f3 0f 5d 15 d2 71 69 03          minss xmm2, dword ptr [rip + 0x36971d2]
0352238a: f3 0f 5c e8                      subss xmm5, xmm0
0352238e: f3 0f 10 05 de 85 d0 03          movss xmm0, dword ptr [rip + 0x3d085de]
03522396: 41 0f 2e 6c 24 18                ucomiss xmm5, dword ptr [r12 + 0x18]
0352239c: 0f 28 c8                         movaps xmm1, xmm0
0352239f: 76 1a                            jbe 0x35223bb
035223a1: f3 41 0f 10 5c 24 1c             movss xmm3, dword ptr [r12 + 0x1c]
035223a8: f3 41 0f 10 4c 24 20             movss xmm1, dword ptr [r12 + 0x20]
035223af: f3 0f 5c cb                      subss xmm1, xmm3
035223b3: f3 0f 59 ca                      mulss xmm1, xmm2
035223b7: f3 0f 58 cb                      addss xmm1, xmm3
035223bb: 41 0f 2e 6c 24 0c                ucomiss xmm5, dword ptr [r12 + 0xc]
035223c1: 76 1a                            jbe 0x35223dd
035223c3: f3 41 0f 10 5c 24 10             movss xmm3, dword ptr [r12 + 0x10]
035223ca: f3 41 0f 10 44 24 14             movss xmm0, dword ptr [r12 + 0x14]
035223d1: f3 0f 5c c3                      subss xmm0, xmm3
035223d5: f3 0f 59 c2                      mulss xmm0, xmm2
035223d9: f3 0f 58 c3                      addss xmm0, xmm3
035223dd: f3 41 0f 59 cb                   mulss xmm1, xmm11
035223e2: 41 0f 28 fb                      movaps xmm7, xmm11
035223e6: f3 0f 59 7c 24 40                mulss xmm7, dword ptr [rsp + 0x40]
035223ec: f3 41 0f 58 f8                   addss xmm7, xmm8
035223f1: f3 0f 10 9c 24 a0 00 00 00       movss xmm3, dword ptr [rsp + 0xa0]
035223fa: f3 0f 5c df                      subss xmm3, xmm7
035223fe: 0f 28 15 6b f6 6c 03             movaps xmm2, xmmword ptr [rip + 0x36cf66b]
03522405: 41 0f 54 d3                      andps xmm2, xmm11
03522409: 45 0f 57 c0                      xorps xmm8, xmm8
0352240d: 0f 2e 15 1c 85 d0 03             ucomiss xmm2, dword ptr [rip + 0x3d0851c]
03522414: 76 0e                            jbe 0x3522424
03522416: f3 44 0f 10 05 3d 71 69 03       movss xmm8, dword ptr [rip + 0x369713d]
0352241f: f3 45 0f 5e c3                   divss xmm8, xmm11
03522424: f3 41 0f 59 f0                   mulss xmm6, xmm8
03522429: f3 0f 59 f3                      mulss xmm6, xmm3
0352242d: 0f 28 15 3c f6 6c 03             movaps xmm2, xmmword ptr [rip + 0x36cf63c]
03522434: 0f 54 d6                         andps xmm2, xmm6
03522437: 0f 2e d1                         ucomiss xmm2, xmm1
0352243a: 0f 83 f3 05 00 00                jae 0x3522a33
03522440: f3 0f 58 74 24 40                addss xmm6, dword ptr [rsp + 0x40]
03522446: 0f 28 0d 23 f6 6c 03             movaps xmm1, xmmword ptr [rip + 0x36cf623]
0352244d: 0f 54 ce                         andps xmm1, xmm6
03522450: 0f 2e c8                         ucomiss xmm1, xmm0
03522453: 0f 83 da 05 00 00                jae 0x3522a33
03522459: f3 44 0f 11 44 24 50             movss dword ptr [rsp + 0x50], xmm8
03522460: f3 44 0f 11 74 24 34             movss dword ptr [rsp + 0x34], xmm14
03522467: f3 44 0f 5c 54 24 58             subss xmm10, dword ptr [rsp + 0x58]
0352246e: f3 44 0f 5c 6c 24 5c             subss xmm13, dword ptr [rsp + 0x5c]
03522475: f3 0f 5c 64 24 60                subss xmm4, dword ptr [rsp + 0x60]
0352247b: 41 0f 28 c5                      movaps xmm0, xmm13
0352247f: f3 0f 59 84 24 f0 00 00 00       mulss xmm0, dword ptr [rsp + 0xf0]
03522488: f3 0f 11 44 24 40                movss dword ptr [rsp + 0x40], xmm0
0352248e: 41 0f 28 ca                      movaps xmm1, xmm10
03522492: 48 8b 9c 24 a0 02 00 00          mov rbx, qword ptr [rsp + 0x2a0]
0352249a: f3 44 0f 10 43 08                movss xmm8, dword ptr [rbx + 8]
035224a0: f3 45 0f 59 c3                   mulss xmm8, xmm11
035224a5: f3 44 0f 5d 05 d6 a2 d0 03       minss xmm8, dword ptr [rip + 0x3d0a2d6]
035224ae: f3 0f 59 8c 24 00 01 00 00       mulss xmm1, dword ptr [rsp + 0x100]
035224b7: 0f 57 c0                         xorps xmm0, xmm0
035224ba: 44 0f 2e c0                      ucomiss xmm8, xmm0
035224be: f3 0f 11 9c 24 9c 00 00 00       movss dword ptr [rsp + 0x9c], xmm3
035224c7: f3 44 0f 10 35 8c 70 69 03       movss xmm14, dword ptr [rip + 0x369708c]
035224d0: 76 79                            jbe 0x352254b
035224d2: 41 0f 28 c6                      movaps xmm0, xmm14
035224d6: f3 0f 5c 03                      subss xmm0, dword ptr [rbx]
035224da: f3 0f 11 8c 24 98 00 00 00       movss dword ptr [rsp + 0x98], xmm1
035224e3: 41 0f 28 c8                      movaps xmm1, xmm8
035224e7: f3 0f 11 6c 24 70                movss dword ptr [rsp + 0x70], xmm5
035224ed: f3 44 0f 11 54 24 38             movss dword ptr [rsp + 0x38], xmm10
035224f4: 45 0f 28 d5                      movaps xmm10, xmm13
035224f8: 44 0f 28 ec                      movaps xmm13, xmm4
035224fc: e8 df 8e 68 03                   call 0x6bab3e0
03522501: 41 0f 28 ce                      movaps xmm1, xmm14
03522505: f3 0f 5c c8                      subss xmm1, xmm0
03522509: f3 0f 11 4c 24 30                movss dword ptr [rsp + 0x30], xmm1
0352250f: 41 0f 28 c6                      movaps xmm0, xmm14
03522513: f3 0f 5c 43 04                   subss xmm0, dword ptr [rbx + 4]
03522518: f3 45 0f 59 c0                   mulss xmm8, xmm8
0352251d: 41 0f 28 c8                      movaps xmm1, xmm8
03522521: e8 ba 8e 68 03                   call 0x6bab3e0
03522526: f3 0f 10 8c 24 98 00 00 00       movss xmm1, dword ptr [rsp + 0x98]
0352252f: 41 0f 28 e5                      movaps xmm4, xmm13
03522533: 45 0f 28 ea                      movaps xmm13, xmm10
03522537: f3 44 0f 10 54 24 38             movss xmm10, dword ptr [rsp + 0x38]
0352253e: f3 0f 10 6c 24 70                movss xmm5, dword ptr [rsp + 0x70]
03522544: f3 44 0f 5c f0                   subss xmm14, xmm0
03522549: eb 07                            jmp 0x3522552
0352254b: f3 44 0f 11 74 24 30             movss dword ptr [rsp + 0x30], xmm14
03522552: 0f 28 dc                         movaps xmm3, xmm4
03522555: f3 0f 59 9c 24 10 01 00 00       mulss xmm3, dword ptr [rsp + 0x110]
0352255e: f3 0f 10 44 24 40                movss xmm0, dword ptr [rsp + 0x40]
03522564: f3 0f 58 c1                      addss xmm0, xmm1
03522568: f3 0f 11 44 24 40                movss dword ptr [rsp + 0x40], xmm0
0352256e: f3 0f 10 53 24                   movss xmm2, dword ptr [rbx + 0x24]
03522573: f3 0f 59 54 24 34                mulss xmm2, dword ptr [rsp + 0x34]
03522579: f3 0f 5d 15 db 6f 69 03          minss xmm2, dword ptr [rip + 0x3696fdb]
03522581: f3 0f 10 05 eb 83 d0 03          movss xmm0, dword ptr [rip + 0x3d083eb]
03522589: 0f 2e 6b 18                      ucomiss xmm5, dword ptr [rbx + 0x18]
0352258d: 0f 28 c8                         movaps xmm1, xmm0
03522590: 76 1e                            jbe 0x35225b0
03522592: 44 0f 28 c4                      movaps xmm8, xmm4
03522596: f3 0f 10 63 1c                   movss xmm4, dword ptr [rbx + 0x1c]
0352259b: f3 0f 10 4b 20                   movss xmm1, dword ptr [rbx + 0x20]
035225a0: f3 0f 5c cc                      subss xmm1, xmm4
035225a4: f3 0f 59 ca                      mulss xmm1, xmm2
035225a8: f3 0f 58 cc                      addss xmm1, xmm4
035225ac: 41 0f 28 e0                      movaps xmm4, xmm8
035225b0: f3 44 0f 10 44 24 40             movss xmm8, dword ptr [rsp + 0x40]
035225b7: f3 44 0f 58 c3                   addss xmm8, xmm3
035225bc: f3 44 0f 11 44 24 40             movss dword ptr [rsp + 0x40], xmm8
035225c3: 0f 2e 6b 0c                      ucomiss xmm5, dword ptr [rbx + 0xc]
035225c7: 76 16                            jbe 0x35225df
035225c9: f3 0f 10 5b 10                   movss xmm3, dword ptr [rbx + 0x10]
035225ce: f3 0f 10 43 14                   movss xmm0, dword ptr [rbx + 0x14]
035225d3: f3 0f 5c c3                      subss xmm0, xmm3
035225d7: f3 0f 59 c2                      mulss xmm0, xmm2
035225db: f3 0f 58 c3                      addss xmm0, xmm3
035225df: f3 41 0f 59 cb                   mulss xmm1, xmm11
035225e4: 45 0f 28 c3                      movaps xmm8, xmm11
035225e8: f3 45 0f 59 c4                   mulss xmm8, xmm12
035225ed: f3 44 0f 58 84 24 80 00 00 00    addss xmm8, dword ptr [rsp + 0x80]
035225f7: f3 0f 10 54 24 40                movss xmm2, dword ptr [rsp + 0x40]
035225fd: f3 41 0f 5c d0                   subss xmm2, xmm8
03522602: f3 44 0f 59 74 24 50             mulss xmm14, dword ptr [rsp + 0x50]
03522609: f3 44 0f 59 f2                   mulss xmm14, xmm2
0352260e: 0f 28 1d 5b f4 6c 03             movaps xmm3, xmmword ptr [rip + 0x36cf45b]
03522615: 41 0f 54 de                      andps xmm3, xmm14
03522619: 0f 2e d9                         ucomiss xmm3, xmm1
0352261c: 0f 83 11 04 00 00                jae 0x3522a33
03522622: f3 45 0f 58 f4                   addss xmm14, xmm12
03522627: 0f 28 0d 42 f4 6c 03             movaps xmm1, xmmword ptr [rip + 0x36cf442]
0352262e: 41 0f 54 ce                      andps xmm1, xmm14
03522632: 0f 2e c8                         ucomiss xmm1, xmm0
03522635: 0f 83 f8 03 00 00                jae 0x3522a33
0352263b: 48 8b 9c 24 98 02 00 00          mov rbx, qword ptr [rsp + 0x298]
03522643: f3 44 0f 10 63 08                movss xmm12, dword ptr [rbx + 8]
03522649: f3 45 0f 59 e3                   mulss xmm12, xmm11
0352264e: f3 44 0f 5d 25 2d a1 d0 03       minss xmm12, dword ptr [rip + 0x3d0a12d]
03522657: f3 0f 10 44 24 30                movss xmm0, dword ptr [rsp + 0x30]
0352265d: f3 0f 59 c2                      mulss xmm0, xmm2
03522661: f3 0f 11 44 24 30                movss dword ptr [rsp + 0x30], xmm0
03522667: 0f 57 c0                         xorps xmm0, xmm0
0352266a: 44 0f 2e e0                      ucomiss xmm12, xmm0
0352266e: f3 0f 11 64 24 3c                movss dword ptr [rsp + 0x3c], xmm4
03522674: f3 0f 10 05 e0 6e 69 03          movss xmm0, dword ptr [rip + 0x3696ee0]
0352267c: 76 65                            jbe 0x35226e3
0352267e: f3 0f 5c 03                      subss xmm0, dword ptr [rbx]
03522682: 41 0f 28 cc                      movaps xmm1, xmm12
03522686: f3 0f 11 6c 24 70                movss dword ptr [rsp + 0x70], xmm5
0352268c: e8 4f 8d 68 03                   call 0x6bab3e0
03522691: f3 0f 10 15 c3 6e 69 03          movss xmm2, dword ptr [rip + 0x3696ec3]
03522699: f3 0f 11 94 24 80 00 00 00       movss dword ptr [rsp + 0x80], xmm2
035226a2: 0f 28 ca                         movaps xmm1, xmm2
035226a5: f3 0f 5c c8                      subss xmm1, xmm0
035226a9: f3 0f 11 4c 24 38                movss dword ptr [rsp + 0x38], xmm1
035226af: 0f 28 c2                         movaps xmm0, xmm2
035226b2: f3 0f 5c 43 04                   subss xmm0, dword ptr [rbx + 4]
035226b7: f3 45 0f 59 e4                   mulss xmm12, xmm12
035226bc: 41 0f 28 cc                      movaps xmm1, xmm12
035226c0: e8 1b 8d 68 03                   call 0x6bab3e0
035226c5: f3 0f 10 6c 24 70                movss xmm5, dword ptr [rsp + 0x70]
035226cb: f3 0f 10 8c 24 80 00 00 00       movss xmm1, dword ptr [rsp + 0x80]
035226d4: f3 0f 5c c8                      subss xmm1, xmm0
035226d8: f3 0f 11 8c 24 80 00 00 00       movss dword ptr [rsp + 0x80], xmm1
035226e1: eb 0f                            jmp 0x35226f2
035226e3: f3 0f 11 44 24 38                movss dword ptr [rsp + 0x38], xmm0
035226e9: f3 0f 11 84 24 80 00 00 00       movss dword ptr [rsp + 0x80], xmm0
035226f2: 0f 28 9c 24 00 01 00 00          movaps xmm3, xmmword ptr [rsp + 0x100]
035226fa: 44 0f 28 a4 24 f0 00 00 00       movaps xmm12, xmmword ptr [rsp + 0xf0]
03522703: f3 0f 10 44 24 34                movss xmm0, dword ptr [rsp + 0x34]
03522709: f3 0f 59 43 24                   mulss xmm0, dword ptr [rbx + 0x24]
0352270e: f3 0f 10 64 24 30                movss xmm4, dword ptr [rsp + 0x30]
03522714: f3 41 0f 58 e0                   addss xmm4, xmm8
03522719: f3 0f 5d 05 3b 6e 69 03          minss xmm0, dword ptr [rip + 0x3696e3b]
03522721: 44 0f 28 c0                      movaps xmm8, xmm0
03522725: f3 0f 10 0d 47 82 d0 03          movss xmm1, dword ptr [rip + 0x3d08247]
0352272d: 0f 28 d5                         movaps xmm2, xmm5
03522730: 0f 2e 6b 18                      ucomiss xmm5, dword ptr [rbx + 0x18]
03522734: 0f 28 e9                         movaps xmm5, xmm1
03522737: 76 1b                            jbe 0x3522754
03522739: f3 0f 10 43 1c                   movss xmm0, dword ptr [rbx + 0x1c]
0352273e: f3 0f 10 6b 20                   movss xmm5, dword ptr [rbx + 0x20]
03522743: f3 0f 5c e8                      subss xmm5, xmm0
03522747: f3 41 0f 59 e8                   mulss xmm5, xmm8
0352274c: f3 0f 58 e8                      addss xmm5, xmm0
03522750: f3 0f 59 ec                      mulss xmm5, xmm4
03522754: 44 0f 29 74 24 70                movaps xmmword ptr [rsp + 0x70], xmm14
0352275a: 0f 2e 53 0c                      ucomiss xmm2, dword ptr [rbx + 0xc]
0352275e: 76 1b                            jbe 0x352277b
03522760: f3 0f 10 43 10                   movss xmm0, dword ptr [rbx + 0x10]
03522765: f3 0f 10 4b 14                   movss xmm1, dword ptr [rbx + 0x14]
0352276a: f3 0f 5c c8                      subss xmm1, xmm0
0352276e: f3 41 0f 59 c8                   mulss xmm1, xmm8
03522773: f3 0f 58 c8                      addss xmm1, xmm0
03522777: f3 0f 59 cc                      mulss xmm1, xmm4
0352277b: f3 0f 11 64 24 30                movss dword ptr [rsp + 0x30], xmm4
03522781: f3 41 0f 59 eb                   mulss xmm5, xmm11
03522786: 41 0f 28 c3                      movaps xmm0, xmm11
0352278a: f3 0f 59 84 24 60 01 00 00       mulss xmm0, dword ptr [rsp + 0x160]
03522793: f3 0f 58 84 24 30 01 00 00       addss xmm0, dword ptr [rsp + 0x130]
0352279c: 41 0f 28 e3                      movaps xmm4, xmm11
035227a0: f3 41 0f 59 e1                   mulss xmm4, xmm9
035227a5: f3 0f 58 a4 24 40 01 00 00       addss xmm4, dword ptr [rsp + 0x140]
035227ae: f3 45 0f 59 df                   mulss xmm11, xmm15
035227b3: f3 44 0f 58 9c 24 50 01 00 00    addss xmm11, dword ptr [rsp + 0x150]
035227bd: 0f 28 d3                         movaps xmm2, xmm3
035227c0: f3 0f 10 5c 24 40                movss xmm3, dword ptr [rsp + 0x40]
035227c6: f3 0f 59 d3                      mulss xmm2, xmm3
035227ca: f3 0f 58 d0                      addss xmm2, xmm0
035227ce: f3 44 0f 5c d2                   subss xmm10, xmm2
035227d3: 41 0f 28 d4                      movaps xmm2, xmm12
035227d7: f3 0f 59 d3                      mulss xmm2, xmm3
035227db: f3 0f 58 d4                      addss xmm2, xmm4
035227df: f3 44 0f 5c ea                   subss xmm13, xmm2
035227e4: f3 0f 59 9c 24 10 01 00 00       mulss xmm3, dword ptr [rsp + 0x110]
035227ed: f3 41 0f 58 db                   addss xmm3, xmm11
035227f2: f3 44 0f 10 44 24 3c             movss xmm8, dword ptr [rsp + 0x3c]
035227f9: f3 44 0f 5c c3                   subss xmm8, xmm3
035227fe: f3 0f 10 94 24 80 00 00 00       movss xmm2, dword ptr [rsp + 0x80]
03522807: f3 0f 59 54 24 50                mulss xmm2, dword ptr [rsp + 0x50]
0352280d: 44 0f 28 f2                      movaps xmm14, xmm2
03522811: f3 45 0f 59 f2                   mulss xmm14, xmm10
03522816: 0f 28 da                         movaps xmm3, xmm2
03522819: f3 41 0f 59 dd                   mulss xmm3, xmm13
0352281e: f3 44 0f 11 44 24 3c             movss dword ptr [rsp + 0x3c], xmm8
03522825: f3 41 0f 59 d0                   mulss xmm2, xmm8
0352282a: 44 0f 28 c3                      movaps xmm8, xmm3
0352282e: f3 44 0f 59 c3                   mulss xmm8, xmm3
03522833: 45 0f 28 e6                      movaps xmm12, xmm14
03522837: f3 45 0f 59 e6                   mulss xmm12, xmm14
0352283c: f3 45 0f 58 e0                   addss xmm12, xmm8
03522841: 44 0f 28 c2                      movaps xmm8, xmm2
03522845: f3 44 0f 59 c2                   mulss xmm8, xmm2
0352284a: f3 45 0f 58 e0                   addss xmm12, xmm8
0352284f: f3 0f 59 ed                      mulss xmm5, xmm5
03522853: 44 0f 2e e5                      ucomiss xmm12, xmm5
03522857: 0f 83 d6 01 00 00                jae 0x3522a33
0352285d: f3 44 0f 58 b4 24 60 01 00 00    addss xmm14, dword ptr [rsp + 0x160]
03522867: f3 41 0f 58 d9                   addss xmm3, xmm9
0352286c: f3 41 0f 58 d7                   addss xmm2, xmm15
03522871: 0f 28 ea                         movaps xmm5, xmm2
03522874: f3 0f 59 ea                      mulss xmm5, xmm2
03522878: 44 0f 28 c3                      movaps xmm8, xmm3
0352287c: f3 44 0f 59 c3                   mulss xmm8, xmm3
03522881: 45 0f 28 ce                      movaps xmm9, xmm14
03522885: f3 45 0f 59 ce                   mulss xmm9, xmm14
0352288a: f3 45 0f 58 c8                   addss xmm9, xmm8
0352288f: f3 44 0f 58 cd                   addss xmm9, xmm5
03522894: f3 0f 59 c9                      mulss xmm1, xmm1
03522898: 44 0f 2e c9                      ucomiss xmm9, xmm1
0352289c: 0f 83 91 01 00 00                jae 0x3522a33
035228a2: 44 0f 28 e2                      movaps xmm12, xmm2
035228a6: f3 0f 10 94 24 9c 00 00 00       movss xmm2, dword ptr [rsp + 0x9c]
035228af: f3 0f 59 54 24 54                mulss xmm2, dword ptr [rsp + 0x54]
035228b5: f3 0f 58 d7                      addss xmm2, xmm7
035228b9: f3 0f 10 4c 24 38                movss xmm1, dword ptr [rsp + 0x38]
035228bf: f3 44 0f 59 d1                   mulss xmm10, xmm1
035228c4: f3 44 0f 59 e9                   mulss xmm13, xmm1
035228c9: f3 44 0f 10 44 24 3c             movss xmm8, dword ptr [rsp + 0x3c]
035228d0: f3 44 0f 59 c1                   mulss xmm8, xmm1
035228d5: f3 0f 58 44 24 58                addss xmm0, dword ptr [rsp + 0x58]
035228db: f3 44 0f 10 4c 24 30             movss xmm9, dword ptr [rsp + 0x30]
035228e2: 41 0f 28 c9                      movaps xmm1, xmm9
035228e6: 0f 28 ac 24 00 01 00 00          movaps xmm5, xmmword ptr [rsp + 0x100]
035228ee: f3 0f 59 cd                      mulss xmm1, xmm5
035228f2: f3 0f 58 c1                      addss xmm0, xmm1
035228f6: f3 41 0f 58 c2                   addss xmm0, xmm10
035228fb: f3 0f 10 7c 24 5c                movss xmm7, dword ptr [rsp + 0x5c]
03522901: f3 0f 58 fc                      addss xmm7, xmm4
03522905: 41 0f 28 c9                      movaps xmm1, xmm9
03522909: 0f 28 a4 24 f0 00 00 00          movaps xmm4, xmmword ptr [rsp + 0xf0]
03522911: f3 0f 59 cc                      mulss xmm1, xmm4
03522915: f3 0f 58 f9                      addss xmm7, xmm1
03522919: f3 41 0f 58 fd                   addss xmm7, xmm13
0352291e: f3 0f 10 4c 24 60                movss xmm1, dword ptr [rsp + 0x60]
03522924: f3 41 0f 58 cb                   addss xmm1, xmm11
03522929: 44 0f 28 ac 24 10 01 00 00       movaps xmm13, xmmword ptr [rsp + 0x110]
03522932: f3 45 0f 59 cd                   mulss xmm9, xmm13
03522937: f3 41 0f 58 c9                   addss xmm1, xmm9
0352293c: f3 41 0f 58 c8                   addss xmm1, xmm8
03522941: c6 46 68 00                      mov byte ptr [rsi + 0x68], 0
03522945: f3 0f 11 8c 24 a4 00 00 00       movss dword ptr [rsp + 0xa4], xmm1
0352294e: f3 0f 11 bc 24 a8 00 00 00       movss dword ptr [rsp + 0xa8], xmm7
03522957: f3 0f 11 84 24 ac 00 00 00       movss dword ptr [rsp + 0xac], xmm0
03522960: 0f 28 44 24 70                   movaps xmm0, xmmword ptr [rsp + 0x70]
03522965: f3 0f 59 e8                      mulss xmm5, xmm0
03522969: f3 0f 59 e0                      mulss xmm4, xmm0
0352296d: f3 41 0f 59 c5                   mulss xmm0, xmm13
03522972: f3 44 0f 58 f5                   addss xmm14, xmm5
03522977: f3 0f 58 dc                      addss xmm3, xmm4
0352297b: f3 44 0f 58 e0                   addss xmm12, xmm0
03522980: f3 44 0f 11 a4 24 e4 00 00 00    movss dword ptr [rsp + 0xe4], xmm12
0352298a: 48 8d 46 38                      lea rax, [rsi + 0x38]
0352298e: f3 0f 11 9c 24 e8 00 00 00       movss dword ptr [rsp + 0xe8], xmm3
03522997: f3 44 0f 11 b4 24 ec 00 00 00    movss dword ptr [rsp + 0xec], xmm14
035229a1: 49 8b 4f 20                      mov rcx, qword ptr [r15 + 0x20]
035229a5: 48 89 48 20                      mov qword ptr [rax + 0x20], rcx
035229a9: 41 0f 10 07                      movups xmm0, xmmword ptr [r15]
035229ad: 41 0f 10 4f 10                   movups xmm1, xmmword ptr [r15 + 0x10]
035229b2: 0f 11 48 10                      movups xmmword ptr [rax + 0x10], xmm1
035229b6: 0f 11 00                         movups xmmword ptr [rax], xmm0
035229b9: 48 89 74 24 20                   mov qword ptr [rsp + 0x20], rsi
035229be: 48 8d 8c 24 a4 00 00 00          lea rcx, [rsp + 0xa4]
035229c6: 48 8d 94 24 e4 00 00 00          lea rdx, [rsp + 0xe4]
035229ce: 0f 28 de                         movaps xmm3, xmm6
035229d1: e8 6a 00 ff ff                   call 0x3512a40
035229d6: 48 8b 47 0c                      mov rax, qword ptr [rdi + 0xc]
035229da: 48 89 46 0c                      mov qword ptr [rsi + 0xc], rax
035229de: 48 8b 47 1c                      mov rax, qword ptr [rdi + 0x1c]
035229e2: 48 89 46 1c                      mov qword ptr [rsi + 0x1c], rax
035229e6: 41 8b 46 08                      mov eax, dword ptr [r14 + 8]
035229ea: 89 46 74                         mov dword ptr [rsi + 0x74], eax
035229ed: 49 8b 06                         mov rax, qword ptr [r14]
035229f0: 48 89 46 6c                      mov qword ptr [rsi + 0x6c], rax
035229f4: 80 3d 8e c0 c7 04 01             cmp byte ptr [rip + 0x4c7c08e], 1
035229fb: 0f 85 24 f3 ff ff                jne 0x3521d25
03522a01: f3 0f 10 46 04                   movss xmm0, dword ptr [rsi + 4]
03522a06: f3 0f 10 4e 08                   movss xmm1, dword ptr [rsi + 8]
03522a0b: f3 0f 58 46 6c                   addss xmm0, dword ptr [rsi + 0x6c]
03522a10: f3 0f 11 46 04                   movss dword ptr [rsi + 4], xmm0
03522a15: f3 0f 58 4e 70                   addss xmm1, dword ptr [rsi + 0x70]
03522a1a: f3 0f 11 4e 08                   movss dword ptr [rsi + 8], xmm1
03522a1f: f3 0f 10 46 14                   movss xmm0, dword ptr [rsi + 0x14]
03522a24: f3 0f 58 46 74                   addss xmm0, dword ptr [rsi + 0x74]
03522a29: f3 0f 11 46 14                   movss dword ptr [rsi + 0x14], xmm0
03522a2e: e9 f2 f2 ff ff                   jmp 0x3521d25
03522a33: c6 46 68 01                      mov byte ptr [rsi + 0x68], 1
03522a37: 40 84 ed                         test bpl, bpl
03522a3a: 74 36                            je 0x3522a72
03522a3c: 0f 28 84 24 80 01 00 00          movaps xmm0, xmmword ptr [rsp + 0x180]
03522a44: f3 0f 58 46 6c                   addss xmm0, dword ptr [rsi + 0x6c]
03522a49: f3 0f 11 46 04                   movss dword ptr [rsi + 4], xmm0
03522a4e: 0f 28 84 24 70 01 00 00          movaps xmm0, xmmword ptr [rsp + 0x170]
03522a56: f3 0f 58 46 70                   addss xmm0, dword ptr [rsi + 0x70]
03522a5b: f3 0f 11 46 08                   movss dword ptr [rsi + 8], xmm0
03522a60: 0f 28 84 24 20 01 00 00          movaps xmm0, xmmword ptr [rsp + 0x120]
03522a68: f3 0f 58 46 74                   addss xmm0, dword ptr [rsi + 0x74]
03522a6d: f3 0f 11 46 14                   movss dword ptr [rsi + 0x14], xmm0
03522a72: 31 c0                            xor eax, eax
03522a74: 0f 28 b4 24 90 01 00 00          movaps xmm6, xmmword ptr [rsp + 0x190]
03522a7c: 0f 28 bc 24 a0 01 00 00          movaps xmm7, xmmword ptr [rsp + 0x1a0]
03522a84: 44 0f 28 84 24 b0 01 00 00       movaps xmm8, xmmword ptr [rsp + 0x1b0]
03522a8d: 44 0f 28 8c 24 c0 01 00 00       movaps xmm9, xmmword ptr [rsp + 0x1c0]
03522a96: 44 0f 28 94 24 d0 01 00 00       movaps xmm10, xmmword ptr [rsp + 0x1d0]
03522a9f: 44 0f 28 9c 24 e0 01 00 00       movaps xmm11, xmmword ptr [rsp + 0x1e0]
03522aa8: 44 0f 28 a4 24 f0 01 00 00       movaps xmm12, xmmword ptr [rsp + 0x1f0]
03522ab1: 44 0f 28 ac 24 00 02 00 00       movaps xmm13, xmmword ptr [rsp + 0x200]
03522aba: 44 0f 28 b4 24 10 02 00 00       movaps xmm14, xmmword ptr [rsp + 0x210]
03522ac3: 44 0f 28 bc 24 20 02 00 00       movaps xmm15, xmmword ptr [rsp + 0x220]
03522acc: 48 81 c4 30 02 00 00             add rsp, 0x230
03522ad3: 5b                               pop rbx
03522ad4: 5d                               pop rbp
03522ad5: 5f                               pop rdi
03522ad6: 5e                               pop rsi
03522ad7: 41 5c                            pop r12
03522ad9: 41 5e                            pop r14
03522adb: 41 5f                            pop r15
03522add: c3                               ret 
; ============================================================
;  SUPER MARIO ENGINE  -  EL2003 COAL Semester Project
;  Single File Division:
;    - PART 1 (Modules 1-8)  : M. Bilal (25F-0502)
;    - PART 2 (Modules 9-15) : Hassan Anjum (25F-0711)
;  Build : nasm -f bin mr2.asm -o mr2.com
;  Run   : DOSBox  ->  mr2.com
; ============================================================
org 100h
cpu 386                         ; enables near conditional jumps

; ================= CONSTANTS ===================
DISP_WIDTH          equ 320
DISP_HEIGHT         equ 200
VGA_SEGMENT         equ 0A000h
BACKBUF_PARAS       equ 0FA0h               ; 64000 bytes = 4000 paragraphs

CELL_PX             equ 16
GRID_COLS           equ 60
GRID_ROWS           equ 12
GRID_BYTES          equ GRID_COLS*GRID_ROWS ; 720 bytes
VIEW_COLS           equ 20
CAM_LIMIT_X         equ GRID_COLS*CELL_PX-DISP_WIDTH    ; 640
CAM_DEADZONE_X      equ 160
STAGE_END_X         equ GRID_COLS*CELL_PX-CELL_PX       ; 944

CELL_AIR            equ 0
CELL_FLOOR          equ 1
CELL_MASONRY        equ 2
CELL_PRIZE_COIN     equ 3
CELL_PRIZE_MUSH     equ 4
CELL_USED           equ 5
CELL_PICKUP_COIN    equ 11
CELL_GOAL_POLE      equ 12

PAL_BACKDROP        equ 9
PAL_BAR_BG          equ 0
PAL_HEADER_TXT      equ 14
PAL_NUM_TXT         equ 15
PAL_VITAL_ON        equ 12
PAL_VITAL_OFF       equ 8

GFX_FLIP_H          equ 1                   ; flags bit 0: flip horizontally
GFX_FLICKER         equ 2                   ; flags bit 1: draw half the pixels

; ---- scan codes + debug keys ----
KEY_ESC_CODE        equ 01h
KEY_RET_CODE        equ 1Ch
KEY_PAUSE_CODE      equ 19h
KEY_SPRINT_CODE     equ 2Ah
KEY_LEAP_CODE       equ 39h
KEY_L_CODE          equ 4Bh
KEY_R_CODE          equ 4Dh
KEY_U_CODE          equ 48h
KEY_D_CODE          equ 50h
KEY_DBG_SIZE        equ 1Fh                 ; debug: Small/Super
KEY_DBG_RESET       equ 13h                 ; debug: reset level
KEY_DBG_COINS       equ 2Eh                 ; debug: coins = 99
KEY_DBG_TIME        equ 14h                 ; debug: time = 5 s

; ---- timer ----
IRQ0_RELOAD         equ 19886               ; 1193182 / 19886 = ~60 Hz
STEP_TICKS          equ 2                   ; 30 frames per second
HZ_RATE             equ 60
STAGE_SECONDS       equ 300

; ---- physics (sub-pixel velocity & gravity) ----
RUN_ACCEL           equ 0020h
GROUND_DRAG         equ 0010h
CAP_WALK_VX         equ 0180h
CAP_SPRINT_VX       equ 0280h
FALL_ACCEL          equ 0040h
LEAP_IMPULSE        equ 0FA80h
LEAP_RELEASE_VY     equ 0FE00h
TERMINAL_VY         equ 0400h

BOX_PAD_L           equ 2                   ; hitbox left offset from plr_x
BOX_PAD_R           equ 13                  ; hitbox right offset (12 px wide)
BOX_MID_X           equ 8

; ---- enemies ----
FOE_SLOTS           equ 8
FOE_STRIDE          equ 16
FOE_KIND            equ 0
FOE_MODE            equ 1
FOE_POS_X           equ 2
FOE_SUB_X           equ 4
FOE_HEADING         equ 5
FOE_POS_Y           equ 6
FOE_SUB_Y           equ 8
FOE_CNT             equ 9
FOE_VEL_Y           equ 10
FOE_SAFE_T          equ 12
KIND_EMPTY          equ 0
KIND_WALKER         equ 1
KIND_TURTLE         equ 2
MODE_DORMANT        equ 0
MODE_PATROL         equ 1
MODE_SQUASHED       equ 2
MODE_CARAPACE       equ 3
MODE_SPINNING       equ 4
WALKER_VX           equ 0080h
TURTLE_VX           equ 00C0h
SPIN_VX             equ 0300h
BOUNCE_LOW_VY       equ 0FD00h
BOUNCE_HIGH_VY      equ 0FC00h
SQUASH_TICKS        equ 30
KICK_SAFE_TICKS     equ 8
MERCY_TICKS         equ 60

; ---- mushrooms ----
ITEM_SLOTS          equ 2
ITEM_STRIDE         equ 10
ITEM_ALIVE          equ 0
ITEM_HEADING        equ 1
ITEM_POS_X          equ 2
ITEM_SUB_X          equ 4
ITEM_SUB_Y          equ 5
ITEM_POS_Y          equ 6
ITEM_VEL_Y          equ 8
ITEM_VX             equ 0100h

; ---- game states ----
PHASE_MENU          equ 0
PHASE_ACTIVE        equ 1
PHASE_HOLD          equ 2
PHASE_FALLING       equ 3
PHASE_RETRY         equ 4
PHASE_CLEAR_ANIM    equ 5
PHASE_SUMMARY       equ 6
PHASE_DEFEAT        equ 7
PHASE_QUIT          equ 8
FALL_ANIM_TICKS     equ 45
RETRY_BANNER_TICKS  equ 60

; ---- death / win sequences ----
DEFEAT_BOUNCE_VY    equ 0FB1Ah              ; upward hop impulse on enemy hit
POLE_LOCK_X         equ 884
POLE_BOTTOM_Y       equ 144
FLOOR_BASE_Y        equ 160
POLE_DROP_VY        equ 3
VICTORY_STEP_VX     equ 2
VICTORY_MARCH_TICKS equ 30
KEEP_DOOR_X         equ 928


; ############################################################
;  PART 1 : CORE ENGINE, GRAPHICS, MAP & HARDWARE INTERRUPTS
;  Done by: M. Bilal (25F-0502)
;  Covers : Main Loop, Double Buffering, Tile/Sprite Drawing,
;           INT 09h Keyboard Handler & INT 08h Timer Handler
; ############################################################

; ============================================================
; PROGRAM ENTRY  (Module 1)
; ============================================================
start:
    mov  ax, 0013h              ; VGA mode 13h (320x200, 256 colours)
    int  10h
    call InitMap
    call AllocFrameBuffer
    jc   near .nomem            ; jump if memory allocation failed

    mov  ax, [backbuf_seg]
    mov  [render_target_seg], ax ; all drawing goes to the off-screen buffer

    push word gfx_player        ; convert every sprite ONCE from ASCII hex to 0..15
    call ConvertSprite
    push word gfx_walker
    call ConvertSprite
    push word gfx_walker_flat
    call ConvertSprite
    push word gfx_turtle
    call ConvertSprite
    push word gfx_carapace
    call ConvertSprite
    push word gfx_powerup
    call ConvertSprite
    push word gfx_coin
    call ConvertSprite

    call InstallKeyboard
    call InstallTimer
    call NewGame
    mov  byte [curr_phase], PHASE_MENU

.frame:
    call WaitTick               ; wait for next 30 FPS tick
    xor  bx, bx
    mov  bl, [curr_phase]
    cmp  bl, PHASE_QUIT
    jae  near .exit
    shl  bx, 1                  ; multiply phase index by 2 (word table)
    call word [phase_handlers + bx]
    call Present                ; copy backbuffer to screen
    call SaveKeys               ; remember keys for edge detection
    jmp  .frame

.exit:
    call CleanExit              ; never returns
.nomem:
    mov  ax, 0003h              ; back to 80x25 text mode
    int  10h
    mov  dx, err_alloc_str
    mov  ah, 09h
    int  21h
    mov  ax, 4C01h
    int  21h

; ============================================================
; MODULE 2 : FillRect
; ============================================================
FillRect:
    push bp
    mov  bp, sp
    push ax
    push cx
    push dx
    push di
    push es
    pushf

    cld
    mov  es, [render_target_seg]
    mov  di, [bp+10]            ; y
    mov  dx, di
    shl  di, 8                  ; y * 256
    shl  dx, 6                  ; y * 64
    add  di, dx                 ; di = y * 320
    add  di, [bp+12]            ; di = y * 320 + x
    mov  al, [bp+4]             ; colour
    mov  dx, [bp+6]             ; rows left
    test dx, dx
    jz   near .done
.row:
    mov  cx, [bp+8]             ; width
    push di
    rep  stosb                  ; fill one horizontal row
    pop  di
    add  di, DISP_WIDTH         ; move down to next row
    dec  dx
    jnz  near .row
.done:
    popf
    pop  es
    pop  di
    pop  dx
    pop  cx
    pop  ax
    pop  bp
    ret  10

; ============================================================
; MODULE 3 : Level Map
; ============================================================
InitMap:
    push bx
    push cx
    mov  bx, base_grid_data
    mov  cx, GRID_BYTES
.conv:
    sub  byte [bx], '0'
    inc  bx
    loop .conv
    call ResetMap
    pop  cx
    pop  bx
    ret

ResetMap:
    pushf
    push cx
    push si
    push di
    push es
    push ds
    pop  es
    cld
    mov  si, base_grid_data
    mov  di, live_grid_data
    mov  cx, GRID_BYTES
    rep  movsb
    pop  es
    pop  di
    pop  si
    pop  cx
    popf
    ret

GetTile:
    push bp
    mov  bp, sp
    push bx
    push cx
    push si

    mov  cx, [bp+4]             ; py
    test cx, cx
    js   near .sky              ; above map -> sky
    shr  cx, 4                  ; row = py / 16
    cmp  cx, GRID_ROWS
    jae  near .sky              ; below map -> sky (pits are open)

    mov  bx, [bp+6]             ; px
    test bx, bx
    js   near .solid            ; left of map -> solid wall
    shr  bx, 4                  ; col = px / 16
    cmp  bx, GRID_COLS
    jae  near .solid            ; right of map -> solid wall

    mov  ax, cx
    shl  ax, 6                  ; row * 64
    shl  cx, 2                  ; row * 4
    sub  ax, cx                 ; row * 60
    add  ax, bx                 ; + col
    mov  si, ax
    mov  bx, live_grid_data
    xor  ax, ax
    mov  al, [bx+si]
    jmp  .done
.sky:
    xor  ax, ax
    jmp  .done
.solid:
    mov  ax, CELL_FLOOR
.done:
    pop  si
    pop  cx
    pop  bx
    pop  bp
    ret  4

DrawTile:
    push bp
    mov  bp, sp
    push ax
    push bx
    push cx
    push dx

    cmp  word [bp+4], CELL_PICKUP_COIN
    jne  near .notcoin
    push word [bp+8]            ; x (DrawSprite clips off-screen pixels itself)
    push word [bp+6]            ; y
    push word gfx_coin          ; round coin sprite instead of a flat square
    push word 0                 ; flags
    call DrawSprite
    jmp  near .done
.notcoin:
    mov  ax, [bp+8]             ; x
    mov  cx, CELL_PX            ; visible width = 16
    cmp  ax, 0
    jge  near .rightclip
    add  cx, ax                 ; partially off left edge: width = 16 + x
    jle  near .done             ; completely off left edge
    xor  ax, ax                 ; clamp x to 0
    jmp  .draw
.rightclip:
    mov  dx, DISP_WIDTH
    sub  dx, ax                 ; space left before right edge
    jle  near .done             ; completely off right edge
    cmp  cx, dx
    jbe  near .draw
    mov  cx, dx                 ; clamp width to remaining screen space
.draw:
    mov  bx, [bp+4]
    mov  dl, [bx+cell_pal_lut]  ; look up VGA colour for tile code
    xor  dh, dh
    push ax                     ; x
    push word [bp+6]            ; y
    push cx                     ; w
    push word CELL_PX           ; h
    push dx                     ; colour
    call FillRect
.done:
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    pop  bp
    ret  6

DrawMap:
    push bp
    mov  bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    xor  si, si                 ; SI = row (0..11)
.rowloop:
    xor  di, di                 ; DI = screen tile column (0..20)
.colloop:
    mov  bx, [bp+4]
    shr  bx, 4                  ; first visible map column = camera_x / 16
    add  bx, di                 ; BX = current map column
    cmp  bx, GRID_COLS
    jae  near .nextcol

    mov  ax, si
    mov  dx, ax
    shl  ax, 6                  ; row * 64
    shl  dx, 2                  ; row * 4
    sub  ax, dx                 ; row * 60
    add  ax, bx
    mov  bx, ax
    mov  al, [bx+live_grid_data]
    xor  ah, ah                 ; AX = tile code
    test ax, ax
    jz   near .nextcol          ; skip sky (already cleared)

    mov  cx, di
    shl  cx, 4                  ; di * 16
    mov  dx, [bp+4]
    and  dx, 15                 ; camera_x mod 16
    sub  cx, dx                 ; screen x
    mov  dx, si
    shl  dx, 4                  ; screen y = row * 16
    push cx
    push dx
    push ax
    call DrawTile
.nextcol:
    inc  di
    cmp  di, VIEW_COLS+1
    jb   near .colloop
    inc  si
    cmp  si, GRID_ROWS
    jb   near .rowloop

    pop  di
    pop  si
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    pop  bp
    ret  2

; ============================================================
; MODULE 4 : Sprites
; ============================================================
ConvertSprite:
    push bp
    mov  bp, sp
    push ax
    push bx
    push cx
    mov  bx, [bp+4]
    mov  cx, 256
.next:
    mov  al, [bx]
    sub  al, '0'
    cmp  al, 9
    jbe  near .store
    sub  al, 7                  ; 'A'..'F' -> 10..15
.store:
    mov  [bx], al
    inc  bx
    loop .next
    pop  cx
    pop  bx
    pop  ax
    pop  bp
    ret  2

DrawSprite:
    push bp
    mov  bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es

    mov  es, [render_target_seg]
    mov  si, [bp+6]             ; SI = current sprite row pointer
    xor  dx, dx                 ; DX = row 0..15
.row:
    mov  ax, [bp+8]
    add  ax, dx                 ; AX = screen y
    cmp  ax, 0
    jl   near .nextrow
    cmp  ax, DISP_HEIGHT
    jge  near .nextrow

    mov  di, ax
    shl  di, 8                  ; y * 256
    shl  ax, 6                  ; y * 64
    add  di, ax                 ; DI = y * 320
    xor  cx, cx                 ; CX = col 0..15
.col:
    mov  bx, cx
    test word [bp+4], GFX_FLIP_H
    jz   near .read
    mov  bx, 15
    sub  bx, cx                 ; mirror horizontally
.read:
    mov  al, [si+bx]
    test al, al
    jz   near .nextcol          ; 0 = transparent pixel

    mov  bx, [bp+10]
    add  bx, cx                 ; BX = screen x
    cmp  bx, 0
    jl   near .nextcol
    cmp  bx, DISP_WIDTH
    jge  near .nextcol

    test word [bp+4], GFX_FLICKER
    jz   near .plot
    push ax
    mov  ax, bx
    add  ax, [bp+8]
    add  ax, dx
    test al, 1                  ; checkerboard flicker when invulnerable
    pop  ax
    jnz  near .nextcol
.plot:
    mov  [es:bx+di], al
.nextcol:
    inc  cx
    cmp  cx, 16
    jb   near .col
.nextrow:
    add  si, 16
    inc  dx
    cmp  dx, 16
    jb   near .row

    pop  es
    pop  di
    pop  si
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    pop  bp
    ret  8

; ============================================================
; MODULE 5 : Frame Buffer (Double Buffering)
; ============================================================
AllocFrameBuffer:
    push bx
    push es
    mov  ax, cs
    mov  es, ax                 ; ES = our program segment
    mov  bx, 1000h              ; shrink program memory to 64 KB
    mov  ah, 4Ah
    int  21h
    jc   near .fail

    mov  bx, BACKBUF_PARAS      ; allocate 64000 bytes (4000 paragraphs)
    mov  ah, 48h
    int  21h
    jc   near .fail

    mov  [backbuf_seg], ax
    clc
.fail:
    pop  es
    pop  bx
    ret

FreeFrameBuffer:
    push ax
    push es
    mov  ax, [backbuf_seg]
    test ax, ax
    jz   near .skip
    mov  es, ax
    mov  ah, 49h
    int  21h
.skip:
    pop  es
    pop  ax
    ret

ClearFrame:
    pushf
    push ax
    push cx
    push di
    push es
    mov  es, [backbuf_seg]
    xor  di, di
    mov  al, PAL_BACKDROP       ; put sky colour in both bytes of AX
    mov  ah, PAL_BACKDROP
    mov  cx, 32000              ; 32000 words = 64000 bytes
    cld
    rep  stosw
    pop  es
    pop  di
    pop  cx
    pop  ax
    popf
    ret

Present:
    pushf
    push ax
    push cx
    push si
    push di
    push ds
    push es
    mov  ax, VGA_SEGMENT
    mov  es, ax
    mov  ds, [backbuf_seg]
    xor  si, si
    xor  di, di
    mov  cx, 32000              ; copy 64000 bytes to VGA memory
    cld
    rep  movsw
    pop  es
    pop  ds
    pop  di
    pop  si
    pop  cx
    pop  ax
    popf
    ret

; ============================================================
; MODULE 7 : Keyboard Interrupt (INT 09h)
; ============================================================
InstallKeyboard:
    push ax
    push bx
    push cx
    push dx
    push di
    push es

    push ds
    pop  es
    cld
    mov  di, key_held_buf
    mov  cx, 128
    xor  al, al
    rep  stosb                  ; clear all key states

    mov  ax, 3509h              ; get original INT 09h handler
    int  21h
    mov  [prev_irq1_off], bx
    mov  [prev_irq1_seg], es

    mov  dx, KeyboardISR        ; install our keyboard handler
    mov  ax, 2509h
    int  21h

    pop  es
    pop  di
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    ret

RestoreKeyboard:
    push ax
    push dx
    push ds
    mov  dx, [prev_irq1_off]
    mov  ds, [prev_irq1_seg]
    mov  ax, 2509h
    int  21h
    pop  ds
    pop  dx
    pop  ax
    ret

KeyboardISR:
    push ax
    push bx

    in   al, 60h                ; read scan code from keyboard port
    cmp  al, 0E0h
    je   near .eoi              ; ignore extended prefix byte

    mov  ah, al                 ; save original byte (bit 7 = 1 means key released)
    xor  bh, bh
    mov  bl, al
    and  bl, 7Fh                ; mask out release bit to get index 0..127
    mov  al, 1                  ; 1 = pressed
    test ah, 80h
    jz   near .store
    xor  al, al                 ; 0 = released
.store:
    mov  [cs:key_held_buf + bx], al

.eoi:
    mov  al, 20h
    out  20h, al                ; acknowledge interrupt to PIC

    pop  bx
    pop  ax
    iret

IsKeyDown:
    push bp
    mov  bp, sp
    push bx
    mov  bx, [bp+4]
    and  bx, 7Fh
    mov  al, [key_held_buf + bx]
    pop  bx
    pop  bp
    ret  2

KeyPressed:
    push bp
    mov  bp, sp
    push bx
    mov  bx, [bp+4]
    and  bx, 7Fh
    xor  al, al
    cmp  byte [key_held_buf + bx], 0
    je   near .done             ; not held now
    cmp  byte [key_last_buf + bx], 0
    jne  near .done             ; was already held last frame
    mov  al, 1
.done:
    pop  bx
    pop  bp
    ret  2

SaveKeys:
    pushf
    push cx
    push si
    push di
    push es
    push ds
    pop  es
    cld
    mov  si, key_held_buf
    mov  di, key_last_buf
    mov  cx, 128
    rep  movsb
    pop  es
    pop  di
    pop  si
    pop  cx
    popf
    ret

; ============================================================
; MODULE 8 : Timer Interrupt (INT 08h) and Game Clock
; ============================================================
InstallTimer:
    push ax
    push bx
    push dx
    push es

    mov  ax, 3508h              ; get original INT 08h handler
    int  21h
    mov  [prev_irq0_off], bx
    mov  [prev_irq0_seg], es

    cli
    mov  dx, TimerISR
    mov  ax, 2508h
    int  21h

    mov  al, 36h                ; set PIT channel 0 to ~60 Hz
    out  43h, al
    mov  al, IRQ0_RELOAD & 0FFh
    out  40h, al
    mov  al, IRQ0_RELOAD >> 8
    out  40h, al
    mov  ax, [sys_ticks]
    mov  [prev_frame_tick], ax
    sti

    pop  es
    pop  dx
    pop  bx
    pop  ax
    ret

RestoreTimer:
    push ax
    push dx
    push ds
    cli
    mov  al, 36h                ; restore default 18.2 Hz PIT rate
    out  43h, al
    xor  al, al
    out  40h, al
    out  40h, al
    mov  dx, [prev_irq0_off]
    mov  ds, [prev_irq0_seg]
    mov  ax, 2508h
    int  21h
    sti
    pop  ds
    pop  dx
    pop  ax
    ret

TimerISR:
    push ax
    inc  word [cs:sys_ticks]
    mov  ax, IRQ0_RELOAD
    add  [cs:pit_chain_acc], ax
    jc   near .chain            ; call original BIOS timer every ~18.2 Hz
    mov  al, 20h
    out  20h, al
    pop  ax
    iret
.chain:
    pop  ax
    jmp  far [cs:prev_irq0_off]

WaitTick:
    push ax
.wait:
    hlt                         ; sleep CPU until next timer interrupt
    mov  ax, [sys_ticks]
    sub  ax, [prev_frame_tick]
    cmp  ax, STEP_TICKS
    jb   near .wait
    mov  ax, [sys_ticks]
    mov  [prev_frame_tick], ax
    pop  ax
    ret

UpdateClock:
    cmp  byte [clock_halted], 0
    jne  near .done
    add  word [sec_tick_acc], STEP_TICKS
    cmp  word [sec_tick_acc], HZ_RATE
    jb   near .done
    sub  word [sec_tick_acc], HZ_RATE
    cmp  word [stage_clock], 0
    je   near .done
    dec  word [stage_clock]
.done:
    ret


; ############################################################
;  PART 2 : PLAYER PHYSICS, COLLISIONS, ENEMY AI, HUD & STATES
;  Done by: Hassan Anjum (25F-0711)
;  Covers : Sub-Pixel Physics, Hitboxes, Camera Scroll,
;           Enemies/Shells, Items, Bitmap Font & Game Screens
; ############################################################

; ============================================================
; MODULE 9 : Player Movement and Physics
; ============================================================
UpdatePlayer:
    push bp
    mov  bp, sp
    push ax
    push bx
    push cx
    pushf

    mov  bx, CAP_WALK_VX        ; max horizontal speed = walk speed
    cmp  word [bp+6], 0
    je   near .lim
    mov  bx, CAP_SPRINT_VX      ; sprint key held -> higher max speed
.lim:
    mov  ax, [bp+8]             ; normalize right key to 0 or 1
    test ax, ax
    jz   near .rnot
    mov  ax, 1
.rnot:
    mov  cx, [bp+10]            ; normalize left key to 0 or 1
    test cx, cx
    jz   near .lnot
    mov  cx, 1
.lnot:
    cmp  ax, cx                 ; both held or neither held -> apply friction
    je   near .friction
    test ax, ax
    jnz  near .goright

    ; ---------- moving LEFT ----------
    mov  byte [plr_dir], 1
    neg  bx                     ; target max speed is negative
    mov  ax, [plr_vx]
    cmp  ax, bx
    jl   near .l_decel          ; already faster than max (e.g. stopped sprinting)
    mov  cx, RUN_ACCEL
    test ax, ax
    jle  near .l_acc
    mov  cx, RUN_ACCEL*2        ; skidding from right to left -> brake faster
.l_acc:
    sub  ax, cx
    cmp  ax, bx
    jge  near .l_store
    mov  ax, bx                 ; clamp to max left speed
.l_store:
    mov  [plr_vx], ax
    jmp  .jump
.l_decel:
    add  ax, GROUND_DRAG
    cmp  ax, bx
    jle  near .l_store
    mov  ax, bx
    jmp  .l_store

    ; ---------- moving RIGHT ----------
.goright:
    mov  byte [plr_dir], 0
    mov  ax, [plr_vx]
    cmp  ax, bx
    jg   near .r_decel
    mov  cx, RUN_ACCEL
    test ax, ax
    jns  near .r_acc
    mov  cx, RUN_ACCEL*2        ; skidding from left to right -> brake faster
.r_acc:
    add  ax, cx
    cmp  ax, bx
    jle  near .r_store
    mov  ax, bx                 ; clamp to max right speed
.r_store:
    mov  [plr_vx], ax
    jmp  .jump
.r_decel:
    sub  ax, GROUND_DRAG
    cmp  ax, bx
    jge  near .r_store
    mov  ax, bx
    jmp  .r_store

    ; ---------- no direction: slow down to 0 ----------
.friction:
    mov  ax, [plr_vx]
    test ax, ax
    jz   near .jump
    js   near .f_neg
    sub  ax, GROUND_DRAG
    jns  near .f_store
    xor  ax, ax
    jmp  .f_store
.f_neg:
    add  ax, GROUND_DRAG
    js   near .f_store
    xor  ax, ax
.f_store:
    mov  [plr_vx], ax

    ; ---------- jump / variable jump height ----------
.jump:
    cmp  word [bp+4], 0
    je   near .nojump
    cmp  byte [leap_btn_held], 0
    jne  near .jmark            ; ignore held jump button
    cmp  byte [plr_grounded], 0
    je   near .jmark            ; can only jump from ground
    mov  word [plr_vy], LEAP_IMPULSE
    mov  byte [plr_grounded], 0
    mov  byte [plr_in_leap], 1  ; upward speed comes from a real jump
.jmark:
    mov  byte [leap_btn_held], 1
    jmp  .gravity
.nojump:
    mov  byte [leap_btn_held], 0
    cmp  byte [plr_in_leap], 0
    je   near .gravity          ; not a real jump (stomp bounce) -> don't cut it
    mov  ax, [plr_vy]
    test ax, ax
    jns  near .gravity          ; already falling
    cmp  ax, LEAP_RELEASE_VY
    jge  near .gravity
    mov  word [plr_vy], LEAP_RELEASE_VY ; cut jump short when button released

    ; ---------- gravity ----------
.gravity:
    mov  ax, [plr_vy]
    add  ax, FALL_ACCEL
    cmp  ax, TERMINAL_VY
    jle  near .g_ok
    mov  ax, TERMINAL_VY
.g_ok:
    mov  [plr_vy], ax

    ; ---------- move one axis at a time ----------
    call MoveHeroX
    call MoveHeroY

    ; ---------- pose: 0 stand, 1 run, 2 jump ----------
    mov  al, 2
    cmp  byte [plr_grounded], 0
    je   near .setpose
    mov  al, 0
    cmp  word [plr_vx], 0
    je   near .setpose
    mov  al, 1
.setpose:
    mov  [plr_anim_state], al

    popf
    pop  cx
    pop  bx
    pop  ax
    pop  bp
    ret  8

; ============================================================
; MODULE 10 : Collision Detection
; ============================================================
IsSolid:
    push bp
    mov  bp, sp
    push word [bp+6]
    push word [bp+4]
    call GetTile
    dec  ax                     ; tile 1..10 becomes 0..9; tile 0 becomes FFFFh
    cmp  ax, 9
    ja   near .no
    mov  ax, 1
    jmp  .done
.no:
    xor  ax, ax
.done:
    pop  bp
    ret  4

HeroHeight:
    mov  ax, 16
    cmp  byte [plr_power_tier], 0
    je   near .done
    mov  ax, 32
.done:
    ret

WallAt:
    push bp
    mov  bp, sp
    push bx
    push cx
    push dx
    call HeroHeight
    mov  cx, ax                 ; CX = height

    mov  bx, [plr_y]
    dec  bx                     ; feet
    push word [bp+4]
    push bx
    call IsSolid
    test ax, ax
    jnz  near .done

    mov  dx, cx
    shr  dx, 1
    mov  bx, [plr_y]
    sub  bx, dx                 ; middle
    push word [bp+4]
    push bx
    call IsSolid
    test ax, ax
    jnz  near .done

    mov  bx, [plr_y]
    sub  bx, cx                 ; head
    push word [bp+4]
    push bx
    call IsSolid
.done:
    pop  dx
    pop  cx
    pop  bx
    pop  bp
    ret  2

MoveHeroX:
    push ax
    push bx
    push cx
    push dx

    mov  cx, [plr_vx]
    sar  cx, 8                  ; whole pixels
    mov  al, [plr_vx]           ; sub-pixel fraction
    add  [plr_sub_x], al
    adc  [plr_x], cx

    mov  ax, [plr_vx]
    test ax, ax
    jz   near .done
    js   near .left

    mov  bx, [plr_x]            ; ----- moving right -----
    add  bx, BOX_PAD_R
    push bx
    call WallAt
    test ax, ax
    jz   near .done
    mov  bx, [plr_x]
    add  bx, BOX_PAD_R
    and  bx, 0FFF0h             ; align to wall tile left edge
    sub  bx, BOX_PAD_R+1
    mov  [plr_x], bx
    jmp  .stop
.left:
    mov  bx, [plr_x]            ; ----- moving left -----
    add  bx, BOX_PAD_L
    push bx
    call WallAt
    test ax, ax
    jz   near .done
    mov  bx, [plr_x]
    add  bx, BOX_PAD_L
    and  bx, 0FFF0h
    add  bx, 16                 ; align to wall tile right edge
    sub  bx, BOX_PAD_L
    mov  [plr_x], bx
.stop:
    mov  word [plr_vx], 0
    mov  byte [plr_sub_x], 0
.done:
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    ret

MoveHeroY:
    push ax
    push bx
    push cx
    push dx

    mov  ax, [plr_y]
    mov  [plr_prev_y], ax       ; remember previous feet y for stomp check
    mov  cx, [plr_vy]
    sar  cx, 8
    mov  al, [plr_vy]
    add  [plr_sub_y], al
    adc  [plr_y], cx
    mov  byte [plr_grounded], 0
    call HeroHeight
    mov  dx, ax                 ; DX = height
    cmp  word [plr_vy], 0
    jl   near .rising

    mov  bx, [plr_y]            ; ----- falling / grounded -----
    mov  ax, [plr_x]
    add  ax, BOX_PAD_L
    push ax
    push bx
    call IsSolid
    test ax, ax
    jnz  near .land
    mov  ax, [plr_x]
    add  ax, BOX_PAD_R
    push ax
    push bx
    call IsSolid
    test ax, ax
    jz   near .pitchk
.land:
    and  word [plr_y], 0FFF0h   ; snap feet onto top of floor tile
    mov  byte [plr_sub_y], 0
    mov  word [plr_vy], 0
    mov  byte [plr_grounded], 1
    mov  byte [combo_hits], 0
    jmp  .pitchk

.rising:
    mov  bx, [plr_y]
    sub  bx, dx                 ; BX = head y
    mov  ax, [plr_x]
    add  ax, BOX_MID_X
    push ax
    push bx
    call IsSolid
    test ax, ax
    jz   near .corners
    mov  ax, [plr_x]            ; head center hit block -> trigger it
    add  ax, BOX_MID_X
    shr  ax, 4
    mov  [bumped_col], ax
    mov  ax, bx
    shr  ax, 4
    mov  [bumped_row], ax
    mov  byte [tile_bumped], 1
    jmp  .bump
.corners:
    mov  ax, [plr_x]
    add  ax, BOX_PAD_L
    push ax
    push bx
    call IsSolid
    test ax, ax
    jnz  near .bump
    mov  ax, [plr_x]
    add  ax, BOX_PAD_R
    push ax
    push bx
    call IsSolid
    test ax, ax
    jz   near .pitchk
.bump:
    and  bx, 0FFF0h
    add  bx, 16                 ; bottom edge of bumped tile
    add  bx, dx                 ; place feet at tile bottom + height
    mov  [plr_y], bx
    mov  byte [plr_sub_y], 0
    mov  word [plr_vy], 0

.pitchk:
    mov  ax, [plr_y]
    sub  ax, dx                 ; top of Mario
    cmp  ax, 192
    jl   near .done
    mov  byte [plr_is_dead], 1  ; fell into a pit
.done:
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    ret

CheckFlag:
    push ax
    push bx
    push cx
    call HeroHeight
    mov  cx, ax
    mov  bx, [plr_y]
    dec  bx
    call .row
    mov  bx, [plr_y]
    mov  ax, cx
    shr  ax, 1
    sub  bx, ax
    call .row
    mov  bx, [plr_y]
    sub  bx, cx
    call .row
    pop  cx
    pop  bx
    pop  ax
    ret
.row:
    mov  ax, [plr_x]
    add  ax, BOX_PAD_L
    push ax
    push bx
    call GetTile
    cmp  ax, CELL_GOAL_POLE
    je   near .hit
    mov  ax, [plr_x]
    add  ax, BOX_PAD_R
    push ax
    push bx
    call GetTile
    cmp  ax, CELL_GOAL_POLE
    jne  near .rowend
.hit:
    cmp  byte [goal_reached], 0
    jne  near .rowend
    mov  byte [goal_reached], 1
    mov  ax, [plr_y]
    dec  ax
    shr  ax, 4
    mov  [goal_hit_row], al
.rowend:
    ret

FlagPoints:
    push bx
    xor  bx, bx
    mov  bl, [goal_hit_row]
    shl  bx, 1
    mov  ax, [pole_score_lut + bx]
    pop  bx
    ret

RectOverlap:
    push bp
    mov  bp, sp
    mov  ax, [bp+10]
    add  ax, [bp+6]             ; b.right
    cmp  [bp+18], ax
    jge  near .no
    mov  ax, [bp+18]
    add  ax, [bp+14]            ; a.right
    cmp  [bp+10], ax
    jge  near .no
    mov  ax, [bp+8]
    add  ax, [bp+4]             ; b.bottom
    cmp  [bp+16], ax
    jge  near .no
    mov  ax, [bp+16]
    add  ax, [bp+12]            ; a.bottom
    cmp  [bp+8], ax
    jge  near .no
    mov  ax, 1
    jmp  .done
.no:
    xor  ax, ax
.done:
    pop  bp
    ret  16

StompTest:
    push bp
    mov  bp, sp
    push bx
    xor  ax, ax
    cmp  word [plr_vy], 0
    jle  near .done             ; must be falling downward
    mov  bx, [bp+4]
    shr  bx, 1
    add  bx, [bp+6]             ; vertical midpoint of enemy
    cmp  [bp+8], bx
    jg   near .done             ; previous feet must be above midpoint
    mov  ax, 1
.done:
    pop  bx
    pop  bp
    ret  6

; ============================================================
; MODULE 6 : Camera and Scrolling
; ============================================================
UpdateCamera:
    push ax
    push bx

    mov  ax, [plr_x]
    mov  bx, ax
    sub  bx, [scroll_offset_x]  ; BX = screen_x
    cmp  bx, CAM_DEADZONE_X
    jle  near .leftwall
    sub  ax, CAM_DEADZONE_X     ; candidate camera_x
    cmp  ax, CAM_LIMIT_X
    jbe  near .nomax
    mov  ax, CAM_LIMIT_X
.nomax:
    cmp  ax, [scroll_offset_x]
    jbe  near .leftwall         ; never scroll backward
    mov  [scroll_offset_x], ax

.leftwall:
    mov  ax, [plr_x]
    cmp  ax, [scroll_offset_x]
    jge  near .rightend
    mov  ax, [scroll_offset_x]  ; block Mario at left screen edge
    mov  [plr_x], ax
    mov  byte [plr_sub_x], 0
    mov  word [plr_vx], 0

.rightend:
    cmp  word [plr_x], STAGE_END_X
    jle  near .done
    mov  word [plr_x], STAGE_END_X
    mov  byte [plr_sub_x], 0
    mov  word [plr_vx], 0
.done:
    pop  bx
    pop  ax
    ret

; ============================================================
; MODULE 11 : Enemies and Shells
; ============================================================
ResetEnemies:
    pushf
    push cx
    push si
    push di
    push es
    push ds
    pop  es
    cld
    mov  si, foe_spawn_list
    mov  di, foe_pool
    mov  cx, FOE_SLOTS*FOE_STRIDE/2
    rep  movsw
    pop  es
    pop  di
    pop  si
    pop  cx
    popf
    ret

UpdateEnemies:
    push cx
    push si
    mov  si, foe_pool
    mov  cx, FOE_SLOTS
.next:
    cmp  byte [si+FOE_KIND], KIND_EMPTY
    je   near .skip
    push si
    call UpdateOneEnemy
.skip:
    add  si, FOE_STRIDE
    loop .next
    pop  si
    pop  cx
    ret

UpdateOneEnemy:
    push bp
    mov  bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov  si, [bp+4]

    cmp  byte [si+FOE_SAFE_T], 0
    je   near .g_ok
    dec  byte [si+FOE_SAFE_T]
.g_ok:
    cmp  byte [si+FOE_MODE], MODE_DORMANT
    jne  near .active
    mov  ax, [si+FOE_POS_X]
    sub  ax, [scroll_offset_x]
    cmp  ax, DISP_WIDTH+CELL_PX
    jge  near .done             ; stay dormant until near screen
    mov  byte [si+FOE_MODE], MODE_PATROL
.active:
    mov  ax, [si+FOE_POS_X]
    sub  ax, [scroll_offset_x]
    cmp  ax, -32
    jl   near .remove           ; despawn far behind camera
    cmp  word [si+FOE_POS_Y], 192
    jge  near .remove           ; despawn in pit

    cmp  byte [si+FOE_MODE], MODE_SQUASHED
    jne  near .notflat
    dec  byte [si+FOE_CNT]
    jz   near .remove           ; squashed timer expired
    jmp  .gravity
.notflat:
    cmp  byte [si+FOE_MODE], MODE_CARAPACE
    je   near .gravity          ; stationary shell doesn't walk

    mov  bx, WALKER_VX
    cmp  byte [si+FOE_KIND], KIND_TURTLE
    jne  near .spd_a
    mov  bx, TURTLE_VX
.spd_a:
    cmp  byte [si+FOE_MODE], MODE_SPINNING
    jne  near .spd_b
    mov  bx, SPIN_VX
.spd_b:
    cmp  byte [si+FOE_HEADING], 0
    je   near .move
    neg  bx                     ; heading 1 = moving left
.move:
    mov  cx, bx
    sar  cx, 8
    mov  al, bl
    add  [si+FOE_SUB_X], al
    adc  [si+FOE_POS_X], cx

    mov  di, [si+FOE_POS_X]     ; leading edge x
    cmp  byte [si+FOE_HEADING], 0
    jne  near .probe
    add  di, 15
.probe:
    mov  dx, [si+FOE_POS_Y]
    add  dx, 8
    push di
    push dx
    call IsSolid
    test ax, ax
    jnz  near .turn
    add  dx, 7
    push di
    push dx
    call IsSolid
    test ax, ax
    jnz  near .turn

    cmp  byte [si+FOE_KIND], KIND_TURTLE
    jne  near .others           ; Koopa turns around at platform ledges
    cmp  byte [si+FOE_MODE], MODE_PATROL
    jne  near .others
    cmp  word [si+FOE_VEL_Y], 0
    jne  near .others
    mov  dx, [si+FOE_POS_Y]
    add  dx, 16
    push di
    push dx
    call IsSolid
    test ax, ax
    jz   near .turn

.others:
    cmp  byte [si+FOE_MODE], MODE_PATROL
    jne  near .after_move
    push si
    call BlockedByEnemy
    test ax, ax
    jz   near .after_move
.turn:
    mov  cx, bx
    sar  cx, 8
    mov  al, bl
    sub  [si+FOE_SUB_X], al
    sbb  [si+FOE_POS_X], cx
    xor  byte [si+FOE_HEADING], 1
    jmp  .gravity
.after_move:
    cmp  byte [si+FOE_MODE], MODE_SPINNING
    jne  near .gravity
    push si
    call ShellKills

.gravity:
    mov  ax, [si+FOE_VEL_Y]
    add  ax, FALL_ACCEL
    cmp  ax, TERMINAL_VY
    jle  near .g_store
    mov  ax, TERMINAL_VY
.g_store:
    mov  [si+FOE_VEL_Y], ax
    mov  cx, ax
    sar  cx, 8
    mov  al, [si+FOE_VEL_Y]
    add  [si+FOE_SUB_Y], al
    adc  [si+FOE_POS_Y], cx

    mov  dx, [si+FOE_POS_Y]
    add  dx, 16                 ; pixel below feet
    mov  ax, [si+FOE_POS_X]
    add  ax, 2
    push ax
    push dx
    call IsSolid
    test ax, ax
    jnz  near .land
    mov  ax, [si+FOE_POS_X]
    add  ax, 13
    push ax
    push dx
    call IsSolid
    test ax, ax
    jz   near .done
.land:
    mov  ax, [si+FOE_POS_Y]
    add  ax, 16
    and  ax, 0FFF0h
    sub  ax, 16
    mov  [si+FOE_POS_Y], ax
    mov  byte [si+FOE_SUB_Y], 0
    mov  word [si+FOE_VEL_Y], 0
    jmp  .done
.remove:
    mov  byte [si+FOE_KIND], KIND_EMPTY
.done:
    pop  di
    pop  si
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    pop  bp
    ret  2

EnemiesTouch:
    push bp
    mov  bp, sp
    push si
    push di
    mov  si, [bp+6]
    mov  di, [bp+4]
    mov  ax, [si+FOE_POS_X]
    sub  ax, [di+FOE_POS_X]
    jns  near .x_abs
    neg  ax
.x_abs:
    cmp  ax, 16
    jge  near .no
    mov  ax, [si+FOE_POS_Y]
    sub  ax, [di+FOE_POS_Y]
    jns  near .y_abs
    neg  ax
.y_abs:
    cmp  ax, 16
    jge  near .no
    mov  ax, 1
    jmp  .done
.no:
    xor  ax, ax
.done:
    pop  di
    pop  si
    pop  bp
    ret  4

BlockedByEnemy:
    push bp
    mov  bp, sp
    push cx
    push si
    push di
    mov  si, [bp+4]
    mov  di, foe_pool
    mov  cx, FOE_SLOTS
.next:
    cmp  di, si
    je   near .skip
    cmp  byte [di+FOE_KIND], KIND_EMPTY
    je   near .skip
    mov  al, [di+FOE_MODE]
    cmp  al, MODE_PATROL
    je   near .test
    cmp  al, MODE_CARAPACE
    jne  near .skip
.test:
    push si
    push di
    call EnemiesTouch
    test ax, ax
    jnz  near .done
.skip:
    add  di, FOE_STRIDE
    loop .next
    xor  ax, ax
.done:
    pop  di
    pop  si
    pop  cx
    pop  bp
    ret  2

ShellKills:
    push bp
    mov  bp, sp
    push ax
    push cx
    push si
    push di
    mov  si, [bp+4]
    mov  di, foe_pool
    mov  cx, FOE_SLOTS
.next:
    cmp  di, si
    je   near .skip
    cmp  byte [di+FOE_KIND], KIND_EMPTY
    je   near .skip
    cmp  byte [di+FOE_MODE], MODE_PATROL
    jne  near .skip
    push si
    push di
    call EnemiesTouch
    test ax, ax
    jz   near .skip
    mov  byte [di+FOE_KIND], KIND_EMPTY
    push word 500
    call AddScore
.skip:
    add  di, FOE_STRIDE
    loop .next
    pop  di
    pop  si
    pop  cx
    pop  ax
    pop  bp
    ret  2

ResolveEnemies:
    push ax
    push cx
    push si
    cmp  byte [plr_is_dead], 0
    jne  near .done
    mov  si, foe_pool
    mov  cx, FOE_SLOTS
.next:
    cmp  byte [si+FOE_KIND], KIND_EMPTY
    je   near .skip
    cmp  byte [si+FOE_SAFE_T], 0
    jne  near .skip
    mov  al, [si+FOE_MODE]
    cmp  al, MODE_PATROL
    je   near .test
    cmp  al, MODE_CARAPACE
    je   near .test
    cmp  al, MODE_SPINNING
    jne  near .skip
.test:
    push si
    call HeroVsEnemy
.skip:
    add  si, FOE_STRIDE
    loop .next
.done:
    pop  si
    pop  cx
    pop  ax
    ret

HeroVsEnemy:
    push bp
    mov  bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    mov  si, [bp+4]

    call HeroHeight
    mov  bx, ax                 ; BX = Mario height
    mov  ax, [plr_x]
    add  ax, BOX_PAD_L
    push ax                     ; a.x
    mov  ax, [plr_y]
    sub  ax, bx
    push ax                     ; a.y
    push word 12                ; a.w
    push bx                     ; a.h
    mov  ax, [si+FOE_POS_X]
    add  ax, 2
    push ax                     ; b.x
    push word [si+FOE_POS_Y]    ; b.y
    push word 12                ; b.w
    push word 16                ; b.h
    call RectOverlap
    test ax, ax
    jz   near .done

    cmp  byte [si+FOE_MODE], MODE_CARAPACE
    je   near .kick

    push word [plr_prev_y]
    push word [si+FOE_POS_Y]
    push word 16
    call StompTest
    test ax, ax
    jnz  near .stomp

    cmp  word [plr_mercy_cnt], 0
    jne  near .done
    call HurtHero
    jmp  .done

.kick:
    mov  ax, [plr_x]
    add  ax, 8
    mov  bx, [si+FOE_POS_X]
    add  bx, 8
    mov  byte [si+FOE_HEADING], 1
    cmp  ax, bx
    jge  near .kick_go
    mov  byte [si+FOE_HEADING], 0
.kick_go:
    mov  byte [si+FOE_MODE], MODE_SPINNING
    mov  byte [si+FOE_SAFE_T], KICK_SAFE_TICKS
    push word 400
    call AddScore
    jmp  .done

.stomp:
    mov  word [plr_vy], BOUNCE_LOW_VY
    mov  byte [plr_in_leap], 0  ; stomp bounce is not a jump -> no short-hop cut
    push word KEY_LEAP_CODE
    call IsKeyDown
    test al, al
    jz   near .bounce
    mov  word [plr_vy], BOUNCE_HIGH_VY
.bounce:
    mov  ax, [si+FOE_POS_Y]
    mov  [plr_y], ax
    mov  byte [plr_sub_y], 0
    mov  byte [plr_grounded], 0
    cmp  byte [si+FOE_KIND], KIND_TURTLE
    je   near .koopa
    mov  byte [si+FOE_MODE], MODE_SQUASHED
    mov  byte [si+FOE_CNT], SQUASH_TICKS
    jmp  .chain
.koopa:
    mov  byte [si+FOE_MODE], MODE_CARAPACE
    mov  byte [si+FOE_SAFE_T], KICK_SAFE_TICKS
.chain:
    call StompScore
.done:
    pop  si
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    pop  bp
    ret  2

StompScore:
    push ax
    push bx
    xor  bx, bx
    mov  bl, [combo_hits]
    cmp  bl, 10
    jae  near .oneup
    shl  bx, 1
    push word [combo_score_lut + bx]
    call AddScore
    inc  byte [combo_hits]
    jmp  .done
.oneup:
    call AddLife
.done:
    pop  bx
    pop  ax
    ret

HurtHero:
    cmp  byte [plr_power_tier], 0
    je   near .die
    mov  byte [plr_power_tier], 0
    mov  byte [plr_vitality], 1
    mov  word [plr_mercy_cnt], MERCY_TICKS
    ret
.die:
    mov  byte [plr_is_dead], 1
    ret

TickInvuln:
    cmp  word [plr_mercy_cnt], 0
    je   near .done
    dec  word [plr_mercy_cnt]
.done:
    ret

AddLife:
    cmp  byte [plr_lives], 99
    jae  near .done
    inc  byte [plr_lives]
.done:
    ret

AddScore:
    push bp
    mov  bp, sp
    push ax
    mov  ax, [bp+4]
    add  [pts_low], ax
    adc  word [pts_high], 0

    cmp  word [pts_high], 0Fh
    jb   near .done             ; below 983,040 -> ok
    ja   near .clamp            ; above 1,048,575 -> cap it
    cmp  word [pts_low], 423Fh
    jbe  near .done             ; <= 999,999 -> ok
.clamp:
    mov  word [pts_high], 0Fh
    mov  word [pts_low], 423Fh
.done:
    pop  ax
    pop  bp
    ret  2

ScoreToText:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov  si, [pts_high]
    mov  di, [pts_low]
    mov  bx, 10
    mov  cx, 6
.div:
    mov  ax, si
    xor  dx, dx
    div  bx
    mov  si, ax
    mov  ax, di
    div  bx
    mov  di, ax
    push dx
    loop .div
    xor  si, si
.pop:
    pop  ax
    add  al, '0'
    mov  [pts_ascii + si], al
    inc  si
    cmp  si, 6
    jb   near .pop

    mov  al, [plr_lives]
    add  al, '0'
    mov  [lives_ascii], al
    mov  al, [plr_vitality]
    add  al, '0'
    mov  [vitality_ascii], al
    pop  di
    pop  si
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    ret

DrawEnemies:
    push ax
    push bx
    push cx
    push dx
    push si
    mov  si, foe_pool
    mov  cx, FOE_SLOTS
.next:
    cmp  byte [si+FOE_KIND], KIND_EMPTY
    je   near .skip
    mov  ax, [si+FOE_POS_X]
    sub  ax, [scroll_offset_x]
    cmp  ax, -16
    jle  near .skip
    cmp  ax, DISP_WIDTH
    jge  near .skip

    mov  bx, gfx_walker
    cmp  byte [si+FOE_KIND], KIND_TURTLE
    je   near .koopa
    cmp  byte [si+FOE_MODE], MODE_SQUASHED
    jne  near .draw
    mov  bx, gfx_walker_flat
    jmp  .draw
.koopa:
    mov  bx, gfx_turtle
    cmp  byte [si+FOE_MODE], MODE_CARAPACE
    jb   near .draw
    mov  bx, gfx_carapace
.draw:
    mov  dl, [si+FOE_HEADING]
    xor  dh, dh
    push ax
    push word [si+FOE_POS_Y]
    push bx
    push dx
    call DrawSprite
.skip:
    add  si, FOE_STRIDE
    loop .next
    pop  si
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    ret

; ============================================================
; MODULE 12 : Blocks, Coins and Power-Ups
; ============================================================
AddCoin:
    push word 200
    call AddScore
    inc  byte [coin_tally]
    cmp  byte [coin_tally], 100
    jb   near .done
    mov  byte [coin_tally], 0
    call AddLife
.done:
    ret

PowerUp:
    mov  byte [plr_power_tier], 1
    mov  byte [plr_vitality], 2
    ret

TriggerBlock:
    push ax
    push bx
    push si
    cmp  byte [tile_bumped], 0
    je   near .done
    mov  byte [tile_bumped], 0
    cmp  word [bumped_col], GRID_COLS
    jae  near .done
    cmp  word [bumped_row], GRID_ROWS
    jae  near .done

    mov  ax, [bumped_row]
    mov  bx, ax
    shl  ax, 6
    shl  bx, 2
    sub  ax, bx                 ; row * 60
    add  ax, [bumped_col]
    mov  si, ax
    mov  al, [live_grid_data + si]

    cmp  al, CELL_PRIZE_COIN
    je   near .qcoin
    cmp  al, CELL_PRIZE_MUSH
    je   near .qmush
    cmp  al, CELL_MASONRY
    jne  near .done
    cmp  byte [plr_power_tier], 0
    je   near .done             ; only Super Mario breaks bricks
    mov  byte [live_grid_data + si], CELL_AIR
    push word 50
    call AddScore
    jmp  .done
.qcoin:
    mov  byte [live_grid_data + si], CELL_USED
    call AddCoin
    jmp  .done
.qmush:
    mov  byte [live_grid_data + si], CELL_USED
    push word [bumped_col]
    push word [bumped_row]
    call SpawnMushroom
.done:
    pop  si
    pop  bx
    pop  ax
    ret

SpawnMushroom:
    push bp
    mov  bp, sp
    push ax
    push cx
    push si
    mov  si, item_pool
    mov  cx, ITEM_SLOTS
.find:
    cmp  byte [si+ITEM_ALIVE], 0
    je   near .found
    add  si, ITEM_STRIDE
    loop .find
    jmp  .done
.found:
    mov  byte [si+ITEM_ALIVE], 1
    mov  byte [si+ITEM_HEADING], 0
    mov  ax, [bp+6]
    shl  ax, 4
    mov  [si+ITEM_POS_X], ax
    mov  byte [si+ITEM_SUB_X], 0
    mov  ax, [bp+4]
    shl  ax, 4
    sub  ax, 16
    mov  [si+ITEM_POS_Y], ax
    mov  byte [si+ITEM_SUB_Y], 0
    mov  word [si+ITEM_VEL_Y], 0
.done:
    pop  si
    pop  cx
    pop  ax
    pop  bp
    ret  4

ResetMushrooms:
    pushf
    push ax
    push cx
    push di
    push es
    push ds
    pop  es
    cld
    mov  di, item_pool
    mov  cx, ITEM_SLOTS*ITEM_STRIDE/2
    xor  ax, ax
    rep  stosw
    pop  es
    pop  di
    pop  cx
    pop  ax
    popf
    ret

UpdateMushrooms:
    push cx
    push si
    mov  si, item_pool
    mov  cx, ITEM_SLOTS
.next:
    cmp  byte [si+ITEM_ALIVE], 0
    je   near .skip
    push si
    call UpdateOneMushroom
.skip:
    add  si, ITEM_STRIDE
    loop .next
    pop  si
    pop  cx
    ret

UpdateOneMushroom:
    push bp
    mov  bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov  si, [bp+4]

    mov  ax, [si+ITEM_POS_X]
    sub  ax, [scroll_offset_x]
    cmp  ax, -32
    jl   near .remove
    cmp  word [si+ITEM_POS_Y], 192
    jge  near .remove

    mov  bx, ITEM_VX
    cmp  byte [si+ITEM_HEADING], 0
    je   near .move
    neg  bx
.move:
    mov  cx, bx
    sar  cx, 8
    mov  al, bl
    add  [si+ITEM_SUB_X], al
    adc  [si+ITEM_POS_X], cx

    mov  di, [si+ITEM_POS_X]
    cmp  byte [si+ITEM_HEADING], 0
    jne  near .probe
    add  di, 15
.probe:
    mov  dx, [si+ITEM_POS_Y]
    add  dx, 8
    push di
    push dx
    call IsSolid
    test ax, ax
    jnz  near .turn
    add  dx, 7
    push di
    push dx
    call IsSolid
    test ax, ax
    jz   near .gravity
.turn:
    mov  cx, bx
    sar  cx, 8
    mov  al, bl
    sub  [si+ITEM_SUB_X], al
    sbb  [si+ITEM_POS_X], cx
    xor  byte [si+ITEM_HEADING], 1

.gravity:
    mov  ax, [si+ITEM_VEL_Y]
    add  ax, FALL_ACCEL
    cmp  ax, TERMINAL_VY
    jle  near .g_store
    mov  ax, TERMINAL_VY
.g_store:
    mov  [si+ITEM_VEL_Y], ax
    mov  cx, ax
    sar  cx, 8
    mov  al, [si+ITEM_VEL_Y]
    add  [si+ITEM_SUB_Y], al
    adc  [si+ITEM_POS_Y], cx

    mov  dx, [si+ITEM_POS_Y]
    add  dx, 16
    mov  ax, [si+ITEM_POS_X]
    add  ax, 2
    push ax
    push dx
    call IsSolid
    test ax, ax
    jnz  near .land
    mov  ax, [si+ITEM_POS_X]
    add  ax, 13
    push ax
    push dx
    call IsSolid
    test ax, ax
    jz   near .done
.land:
    mov  ax, [si+ITEM_POS_Y]
    add  ax, 16
    and  ax, 0FFF0h
    sub  ax, 16
    mov  [si+ITEM_POS_Y], ax
    mov  byte [si+ITEM_SUB_Y], 0
    mov  word [si+ITEM_VEL_Y], 0
    jmp  .done
.remove:
    mov  byte [si+ITEM_ALIVE], 0
.done:
    pop  di
    pop  si
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    pop  bp
    ret  2

CheckMushrooms:
    push ax
    push bx
    push cx
    push si
    call HeroHeight
    mov  bx, ax
    mov  si, item_pool
    mov  cx, ITEM_SLOTS
.next:
    cmp  byte [si+ITEM_ALIVE], 0
    je   near .skip
    mov  ax, [plr_x]
    add  ax, BOX_PAD_L
    push ax
    mov  ax, [plr_y]
    sub  ax, bx
    push ax
    push word 12
    push bx
    mov  ax, [si+ITEM_POS_X]
    add  ax, 2
    push ax
    push word [si+ITEM_POS_Y]
    push word 12
    push word 16
    call RectOverlap
    test ax, ax
    jz   near .skip

    mov  byte [si+ITEM_ALIVE], 0
    push word 1000
    call AddScore
    cmp  byte [plr_power_tier], 0
    jne  near .skip
    call PowerUp
.skip:
    add  si, ITEM_STRIDE
    loop .next
    pop  si
    pop  cx
    pop  bx
    pop  ax
    ret

CollectCoins:
    push ax
    push bx
    push cx
    call HeroHeight
    mov  cx, ax
    mov  bx, [plr_y]
    dec  bx
    call .row
    mov  bx, [plr_y]
    mov  ax, cx
    shr  ax, 1
    sub  bx, ax
    call .row
    mov  bx, [plr_y]
    sub  bx, cx
    call .row
    pop  cx
    pop  bx
    pop  ax
    ret
.row:
    mov  ax, [plr_x]
    add  ax, BOX_PAD_L
    push ax
    push bx
    call TakeCoinAt
    mov  ax, [plr_x]
    add  ax, BOX_PAD_R
    push ax
    push bx
    call TakeCoinAt
    ret

TakeCoinAt:
    push bp
    mov  bp, sp
    push ax
    push bx
    push word [bp+6]
    push word [bp+4]
    call GetTile
    cmp  ax, CELL_PICKUP_COIN
    jne  near .done
    mov  bx, [bp+4]
    shr  bx, 4                  ; row
    mov  ax, bx
    shl  ax, 6
    shl  bx, 2
    sub  ax, bx                 ; row * 60
    mov  bx, [bp+6]
    shr  bx, 4                  ; col
    add  bx, ax
    mov  byte [live_grid_data + bx], CELL_AIR
    call AddCoin
.done:
    pop  bx
    pop  ax
    pop  bp
    ret  4

DrawMushrooms:
    push ax
    push cx
    push si
    mov  si, item_pool
    mov  cx, ITEM_SLOTS
.next:
    cmp  byte [si+ITEM_ALIVE], 0
    je   near .skip
    mov  ax, [si+ITEM_POS_X]
    sub  ax, [scroll_offset_x]
    cmp  ax, -16
    jle  near .skip
    cmp  ax, DISP_WIDTH
    jge  near .skip
    push ax
    push word [si+ITEM_POS_Y]
    push word gfx_powerup
    push word 0
    call DrawSprite
.skip:
    add  si, ITEM_STRIDE
    loop .next
    pop  si
    pop  cx
    pop  ax
    ret

; ============================================================
; MODULE 13 : HUD & Bitmap Font
; ============================================================
DrawGlyph:
    push bp
    mov  bp, sp
    push ax
    push cx
    push dx
    push si
    push di
    push es

    mov  es, [render_target_seg]
    mov  di, [bp+8]             ; y
    mov  ax, di
    shl  di, 8
    shl  ax, 6
    add  di, ax                 ; y * 320
    add  di, [bp+10]            ; + x
    mov  si, [bp+6]
    mov  ah, [bp+4]             ; colour
    mov  dx, 8                  ; 8 rows
.row:
    mov  al, [si]
    mov  cx, 8                  ; 8 pixels per row
    push di
.bit:
    shl  al, 1                  ; shift MSB into Carry Flag
    jnc  near .skip
    mov  [es:di], ah
.skip:
    inc  di
    loop .bit
    pop  di
    add  di, DISP_WIDTH
    inc  si
    dec  dx
    jnz  near .row

    pop  es
    pop  di
    pop  si
    pop  dx
    pop  cx
    pop  ax
    pop  bp
    ret  8

DrawChar:
    push bp
    mov  bp, sp
    push ax
    push bx
    mov  ax, [bp+6]
    xor  ah, ah
    cmp  al, '-'
    je   near .dash
    cmp  al, '0'
    jb   near .blank
    cmp  al, '9'
    jbe  near .digit
    cmp  al, 'A'
    jb   near .blank
    cmp  al, 'Z'
    ja   near .blank
    sub  al, 'A'-10
    jmp  .addr
.digit:
    sub  al, '0'
    jmp  .addr
.dash:
    mov  al, 36
    jmp  .addr
.blank:
    mov  al, 37
.addr:
    mov  bx, ax
    shl  bx, 3                  ; 8 bytes per character glyph
    add  bx, bmp_charset
    push word [bp+10]
    push word [bp+8]
    push bx
    push word [bp+4]
    call DrawGlyph
    pop  bx
    pop  ax
    pop  bp
    ret  8

DrawText:
    push bp
    mov  bp, sp
    push ax
    push dx
    push si
    mov  si, [bp+6]
    mov  dx, [bp+10]
.next:
    mov  al, [si]
    test al, al
    jz   near .done
    xor  ah, ah
    push dx
    push word [bp+8]
    push ax
    push word [bp+4]
    call DrawChar
    add  dx, 8
    inc  si
    jmp  .next
.done:
    pop  si
    pop  dx
    pop  ax
    pop  bp
    ret  8

DrawNumber:
    push bp
    mov  bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov  ax, [bp+8]
    mov  bx, 10
    mov  cx, [bp+6]
    mov  si, cx
.div:
    xor  dx, dx
    div  bx
    push dx
    loop .div
    mov  di, [bp+12]
.pop:
    pop  ax
    add  al, '0'
    xor  ah, ah
    push di
    push word [bp+10]
    push ax
    push word [bp+4]
    call DrawChar
    add  di, 8
    dec  si
    jnz  near .pop
    pop  di
    pop  si
    pop  dx
    pop  cx
    pop  bx
    pop  ax
    pop  bp
    ret  10

DrawHUD:
    push ax
    push bx

    push word 0
    push word 0
    push word DISP_WIDTH
    push word 16
    push word PAL_BAR_BG
    call FillRect

    push word 4
    push word 0
    push word hud_lbl_pts
    push word PAL_HEADER_TXT
    call DrawText
    push word 68
    push word 0
    push word hud_lbl_coins
    push word PAL_HEADER_TXT
    call DrawText
    push word 116
    push word 0
    push word hud_lbl_stage
    push word PAL_HEADER_TXT
    call DrawText
    push word 164
    push word 0
    push word hud_lbl_clock
    push word PAL_HEADER_TXT
    call DrawText
    push word 204
    push word 0
    push word hud_lbl_lives
    push word PAL_HEADER_TXT
    call DrawText
    push word 256
    push word 0
    push word hud_lbl_hp
    push word PAL_HEADER_TXT
    call DrawText

    call ScoreToText
    push word 4
    push word 8
    push word pts_ascii
    push word PAL_NUM_TXT
    call DrawText

    push word 68
    push word 8
    push word 'X'
    push word PAL_NUM_TXT
    call DrawChar
    xor  ax, ax
    mov  al, [coin_tally]
    push word 76
    push word 8
    push ax
    push word 2
    push word PAL_NUM_TXT
    call DrawNumber

    push word 116
    push word 8
    push word hud_val_stage
    push word PAL_NUM_TXT
    call DrawText

    push word 164
    push word 8
    push word [stage_clock]
    push word 3
    push word PAL_NUM_TXT
    call DrawNumber

    push word 204
    push word 8
    push word 'X'
    push word PAL_NUM_TXT
    call DrawChar
    xor  ax, ax
    mov  al, [plr_lives]
    mov  bx, 1
    cmp  al, 10
    jb   near .one
    mov  bx, 2
.one:
    push word 212
    push word 8
    push ax
    push bx
    push word PAL_NUM_TXT
    call DrawNumber

    push word 256
    push word 8
    push word bmp_heart_icon
    push word PAL_VITAL_ON
    call DrawGlyph
    mov  bx, PAL_VITAL_OFF
    cmp  byte [plr_vitality], 2
    jb   near .second
    mov  bx, PAL_VITAL_ON
.second:
    push word 266
    push word 8
    push word bmp_heart_icon
    push bx
    call DrawGlyph

    pop  bx
    pop  ax
    ret

; ============================================================
; MODULE 14 / 15 : Game States, Screens, Restart & Clean Exit
; ============================================================
ResetHero:
    mov  word [plr_x], 32
    mov  byte [plr_sub_x], 0
    mov  word [plr_y], 160
    mov  byte [plr_sub_y], 0
    mov  word [plr_prev_y], 160
    mov  word [plr_vx], 0
    mov  word [plr_vy], 0
    mov  byte [plr_power_tier], 0
    mov  byte [plr_vitality], 1
    mov  byte [plr_grounded], 1
    mov  byte [plr_dir], 0
    mov  byte [plr_anim_state], 0
    mov  byte [leap_btn_held], 0
    mov  byte [combo_hits], 0
    mov  word [plr_mercy_cnt], 0
    mov  byte [plr_is_dead], 0
    mov  byte [plr_hidden], 0
    mov  byte [clear_step], 0
    mov  word [scroll_offset_x], 0
    mov  word [stage_clock], STAGE_SECONDS
    mov  word [sec_tick_acc], 0
    ret

ResetLevel:
    call ResetMap
    call ResetEnemies
    call ResetMushrooms
    call ResetHero
    mov  byte [goal_reached], 0
    mov  byte [tile_bumped], 0
    mov  byte [clock_halted], 0
    ret

NewGame:
    mov  word [pts_low], 0
    mov  word [pts_high], 0
    mov  byte [coin_tally], 0
    mov  byte [plr_lives], 3
    call ResetLevel
    ret

DrawBox:
    push bp
    mov  bp, sp
    push ax
    push word [bp+14]
    push word [bp+12]
    push word [bp+10]
    push word [bp+8]
    push word [bp+6]
    call FillRect
    mov  ax, [bp+14]
    add  ax, 2
    push ax
    mov  ax, [bp+12]
    add  ax, 2
    push ax
    mov  ax, [bp+10]
    sub  ax, 4
    push ax
    mov  ax, [bp+8]
    sub  ax, 4
    push ax
    push word [bp+4]
    call FillRect
    pop  ax
    pop  bp
    ret  12

DrawTextC:
    push bp
    mov  bp, sp
    push ax
    push si
    mov  si, [bp+6]
    xor  ax, ax
.len:
    cmp  byte [si], 0
    je   near .got
    inc  si
    inc  ax
    jmp  .len
.got:
    shl  ax, 3
    neg  ax
    add  ax, DISP_WIDTH
    shr  ax, 1
    push ax
    push word [bp+8]
    push word [bp+6]
    push word [bp+4]
    call DrawText
    pop  si
    pop  ax
    pop  bp
    ret  6

DrawMario:
    push ax
    cmp  byte [plr_hidden], 0
    jne  near .done
    test word [plr_mercy_cnt], 1
    jnz  near .done             ; blink every second frame while invulnerable
    mov  ax, [plr_x]
    sub  ax, [scroll_offset_x]
    mov  [view_px_x], ax
    mov  ax, [plr_y]
    sub  ax, 16
    mov  [view_px_y], ax
    xor  ax, ax
    mov  al, [plr_dir]
    mov  [blit_opts], ax
    push word [view_px_x]
    push word [view_px_y]
    push word gfx_player
    push word [blit_opts]
    call DrawSprite
    cmp  byte [plr_power_tier], 0
    je   near .done
    mov  ax, [view_px_y]
    sub  ax, 16                 ; draw upper half when Super Mario
    push word [view_px_x]
    push ax
    push word gfx_player
    push word [blit_opts]
    call DrawSprite
.done:
    pop  ax
    ret

DrawWorld:
    call ClearFrame
    push word [scroll_offset_x]
    call DrawMap
    call DrawMushrooms
    call DrawEnemies
    call DrawMario
    call DrawHUD
    ret

DebugKeys:
    push ax
    push word KEY_DBG_SIZE
    call KeyPressed
    test al, al
    jz   near .c
    xor  byte [plr_power_tier], 1
    mov  al, [plr_power_tier]
    inc  al
    mov  [plr_vitality], al
.c:
    push word KEY_DBG_COINS
    call KeyPressed
    test al, al
    jz   near .t
    mov  byte [coin_tally], 99
.t:
    push word KEY_DBG_TIME
    call KeyPressed
    test al, al
    jz   near .r
    mov  word [stage_clock], 5
.r:
    push word KEY_DBG_RESET
    call KeyPressed
    test al, al
    jz   near .done
    call ResetLevel
.done:
    pop  ax
    ret

StateTitle:
    push ax
    push word KEY_U_CODE
    call KeyPressed
    test al, al
    jz   near .down
    mov  byte [title_cursor], 0
.down:
    push word KEY_D_CODE
    call KeyPressed
    test al, al
    jz   near .esc
    mov  byte [title_cursor], 1
.esc:
    push word KEY_ESC_CODE
    call KeyPressed
    test al, al
    jz   near .enter
    mov  byte [curr_phase], PHASE_QUIT
    jmp  .done
.enter:
    push word KEY_RET_CODE
    call KeyPressed
    test al, al
    jz   near .draw
    cmp  byte [title_cursor], 0
    jne  near .exitsel
    call NewGame
    mov  byte [curr_phase], PHASE_ACTIVE
    jmp  .done
.exitsel:
    mov  byte [curr_phase], PHASE_QUIT
    jmp  .done

.draw:
    push word 0                 ; sky
    push word 0
    push word DISP_WIDTH
    push word DISP_HEIGHT
    push word 9
    call FillRect
    push word 0                 ; brick border
    push word 0
    push word DISP_WIDTH
    push word 16
    push word 4
    call FillRect
    push word 0
    push word 184
    push word DISP_WIDTH
    push word 16
    push word 4
    call FillRect
    push word 0
    push word 0
    push word 16
    push word DISP_HEIGHT
    push word 4
    call FillRect
    push word 304
    push word 0
    push word 16
    push word DISP_HEIGHT
    push word 4
    call FillRect
    push word 16                ; ground & grass
    push word 160
    push word 288
    push word 24
    push word 6
    call FillRect
    push word 16
    push word 160
    push word 288
    push word 4
    push word 2
    call FillRect

    push word 40
    push word str_game_name
    push word 12
    call DrawTextC
    push word 56
    push word str_sub_name
    push word 15
    call DrawTextC

    push word 100
    push word 88
    push word 120
    push word 44
    push word 15
    push word 0
    call DrawBox
    push word 124
    push word 98
    push word str_opt_play
    push word 14
    call DrawText
    push word 124
    push word 114
    push word str_opt_quit
    push word 15
    call DrawText
    xor  ax, ax
    mov  al, [title_cursor]
    shl  ax, 4
    add  ax, 99
    push word 110
    push ax
    push word 6
    push word 6
    push word 14
    call FillRect

    push word 24
    push word 144
    push word gfx_player
    push word 0
    call DrawSprite
    push word 280
    push word 144
    push word gfx_walker
    push word GFX_FLIP_H
    call DrawSprite
    push word 168
    push word str_credits
    push word 15
    call DrawTextC
.done:
    pop  ax
    ret

StatePlaying:
    push ax
    push word KEY_PAUSE_CODE
    call KeyPressed
    test al, al
    jz   near .nopause
    mov  byte [curr_phase], PHASE_HOLD
    jmp  .done
.nopause:
    push word KEY_ESC_CODE
    call KeyPressed
    test al, al
    jz   near .run
    mov  byte [curr_phase], PHASE_MENU
    jmp  .done
.run:
    call DebugKeys

    push word KEY_L_CODE
    call IsKeyDown
    xor  ah, ah
    push ax
    push word KEY_R_CODE
    call IsKeyDown
    xor  ah, ah
    push ax
    push word KEY_SPRINT_CODE
    call IsKeyDown
    xor  ah, ah
    push ax
    push word KEY_LEAP_CODE
    call IsKeyDown
    xor  ah, ah
    push ax
    call UpdatePlayer

    call UpdateEnemies
    call UpdateMushrooms

    call ResolveEnemies
    call CheckMushrooms
    call CollectCoins
    call TriggerBlock

    call TickInvuln
    call UpdateClock
    cmp  word [stage_clock], 0
    jne  near .time_ok
    mov  byte [plr_is_dead], 1
.time_ok:

    call CheckFlag
    cmp  byte [plr_is_dead], 0
    jne  near .dead
    cmp  byte [goal_reached], 0
    jne  near .won
    call UpdateCamera
    call DrawWorld
    jmp  .done

.dead:
    call StartDeath
    mov  byte [curr_phase], PHASE_FALLING
    mov  word [phase_delay_cnt], FALL_ANIM_TICKS
    jmp  .done
.won:
    call FlagPoints
    push ax
    call AddScore
    call StartWin
.done:
    pop  ax
    ret

StatePaused:
    push ax
    push word KEY_PAUSE_CODE
    call KeyPressed
    test al, al
    jz   near .esc
    mov  byte [curr_phase], PHASE_ACTIVE
    jmp  .done
.esc:
    push word KEY_ESC_CODE
    call KeyPressed
    test al, al
    jz   near .draw
    mov  byte [curr_phase], PHASE_MENU
    jmp  .done
.draw:
    call DrawWorld
    push word 80
    push word 76
    push word 160
    push word 48
    push word 15
    push word 0
    call DrawBox
    push word 88
    push word str_hold_hdr
    push word 14
    call DrawTextC
    push word 104
    push word str_hold_hint
    push word 15
    call DrawTextC
.done:
    pop  ax
    ret

StartDeath:
    mov  word [plr_mercy_cnt], 0
    mov  word [plr_vx], 0
    mov  byte [clock_halted], 1
    cmp  word [plr_y], 192
    jge  near .done             ; pit death -> no upward hop
    mov  word [plr_vy], DEFEAT_BOUNCE_VY
.done:
    ret

StateDying:
    push ax
    push cx
    mov  ax, [plr_vy]
    add  ax, FALL_ACCEL
    mov  [plr_vy], ax
    mov  cx, ax
    sar  cx, 8
    add  [plr_sub_y], al
    adc  [plr_y], cx
    call DrawWorld
    dec  word [phase_delay_cnt]
    jnz  near .done
    dec  byte [plr_lives]
    jz   near .gameover
    mov  byte [curr_phase], PHASE_RETRY
    mov  word [phase_delay_cnt], RETRY_BANNER_TICKS
    jmp  .done
.gameover:
    mov  byte [curr_phase], PHASE_DEFEAT
.done:
    pop  cx
    pop  ax
    ret

StateLifeLost:
    push ax
    push word 0
    push word 0
    push word DISP_WIDTH
    push word DISP_HEIGHT
    push word 0
    call FillRect
    push word 56
    push word str_stage_hdr
    push word 15
    call DrawTextC
    push word 128
    push word 88
    push word gfx_player
    push word 0
    call DrawSprite
    push word 156
    push word 96
    push word 'X'
    push word 15
    call DrawChar
    xor  ax, ax
    mov  al, [plr_lives]
    push word 172
    push word 96
    push ax
    push word 2
    push word 15
    call DrawNumber
    push word 130
    push word str_rem_lives
    push word 14
    call DrawTextC
    dec  word [phase_delay_cnt]
    jnz  near .done
    call ResetLevel
    mov  byte [curr_phase], PHASE_ACTIVE
.done:
    pop  ax
    ret

StartWin:
    mov  word [plr_x], POLE_LOCK_X
    mov  byte [plr_sub_x], 0
    mov  word [plr_vx], 0
    mov  word [plr_vy], 0
    mov  byte [plr_dir], 0
    mov  word [plr_mercy_cnt], 0
    mov  byte [clock_halted], 1
    mov  byte [clear_step], 0
    mov  byte [plr_hidden], 0
    mov  byte [curr_phase], PHASE_CLEAR_ANIM
    ret

StateWin:
    push ax
    push bx
    push dx
    cmp  byte [clear_step], 0
    jne  near .walk

    mov  ax, [plr_y]            ; phase 0: slide down flagpole
    add  ax, POLE_DROP_VY
    cmp  ax, POLE_BOTTOM_Y
    jl   near .slide_set
    mov  ax, POLE_BOTTOM_Y
    mov  byte [clear_step], 1
    mov  word [phase_delay_cnt], VICTORY_MARCH_TICKS
.slide_set:
    mov  [plr_y], ax
    jmp  .draw

.walk:                          ; phase 1: march into castle
    add  word [plr_x], VICTORY_STEP_VX
    mov  ax, [plr_x]
    mov  bx, POLE_BOTTOM_Y
    cmp  ax, 904
    jl   near .feet
    mov  bx, FLOOR_BASE_Y
.feet:
    mov  [plr_y], bx
    cmp  ax, KEEP_DOOR_X
    jl   near .timer
    mov  byte [plr_hidden], 1
.timer:
    dec  word [phase_delay_cnt]
    jnz  near .draw

    mov  ax, [stage_clock]
    mov  bx, 50
    mul  bx
    mov  [clock_reward], ax
    push ax
    call AddScore
    mov  byte [curr_phase], PHASE_SUMMARY
    jmp  .done
.draw:
    call DrawWorld
.done:
    pop  dx
    pop  bx
    pop  ax
    ret

StateComplete:
    push ax
    push word KEY_RET_CODE
    call KeyPressed
    test al, al
    jz   near .draw
    mov  byte [curr_phase], PHASE_MENU
    jmp  .done
.draw:
    call ScoreToText
    push word 0
    push word 0
    push word DISP_WIDTH
    push word DISP_HEIGHT
    push word 0
    call FillRect
    push word 40
    push word 24
    push word 240
    push word 152
    push word 14
    push word 0
    call DrawBox
    push word 40
    push word str_stage_clear
    push word 14
    call DrawTextC
    push word 72
    push word 70
    push word hud_lbl_coins
    push word 15
    call DrawText
    push word 200
    push word 70
    push word 'X'
    push word 15
    call DrawChar
    xor  ax, ax
    mov  al, [coin_tally]
    push word 208
    push word 70
    push ax
    push word 2
    push word 15
    call DrawNumber
    push word 72
    push word 86
    push word str_rem_time
    push word 15
    call DrawText
    push word 200
    push word 86
    push word [stage_clock]
    push word 3
    push word 15
    call DrawNumber
    push word 72
    push word 102
    push word str_time_pts
    push word 15
    call DrawText
    push word 200
    push word 102
    push word [clock_reward]
    push word 5
    push word 15
    call DrawNumber
    push word 72
    push word 118
    push word str_total_pts
    push word 14
    call DrawText
    push word 200
    push word 118
    push word pts_ascii
    push word 14
    call DrawText
    push word 150
    push word str_next_prompt
    push word 10
    call DrawTextC
.done:
    pop  ax
    ret

StateGameOver:
    push ax
    push word KEY_RET_CODE
    call KeyPressed
    test al, al
    jz   near .draw
    mov  byte [curr_phase], PHASE_MENU
    jmp  .done
.draw:
    call ScoreToText
    push word 0
    push word 0
    push word DISP_WIDTH
    push word DISP_HEIGHT
    push word 0
    call FillRect
    push word 48
    push word 40
    push word 224
    push word 120
    push word 4
    push word 0
    call DrawBox
    push word 56
    push word str_defeat_hdr
    push word 12
    call DrawTextC
    push word 72
    push word 88
    push word str_total_pts
    push word 15
    call DrawText
    push word 192
    push word 88
    push word pts_ascii
    push word 15
    call DrawText
    push word 72
    push word 104
    push word hud_lbl_coins
    push word 14
    call DrawText
    push word 192
    push word 104
    push word 'X'
    push word 14
    call DrawChar
    xor  ax, ax
    mov  al, [coin_tally]
    push word 200
    push word 104
    push ax
    push word 2
    push word 14
    call DrawNumber
    push word 72
    push word 120
    push word hud_lbl_clock
    push word 14
    call DrawText
    push word 192
    push word 120
    push word [stage_clock]
    push word 3
    push word 14
    call DrawNumber
    push word 140
    push word str_menu_prompt
    push word 10
    call DrawTextC
.done:
    pop  ax
    ret

CleanExit:
    call RestoreTimer
    call RestoreKeyboard
    call FreeFrameBuffer
    mov  ax, 0003h
    int  10h
    mov  ax, 0C00h
    int  21h
    mov  ax, 4C00h
    int  21h

; ============================================================
; DATA SECTION (Variables, Level Grid, Font & Sprites)
; ============================================================
backbuf_seg         dw 0
render_target_seg   dw VGA_SEGMENT
scroll_offset_x     dw 0
err_alloc_str       db "Not enough memory for frame buffer.$"

; ---- keyboard ----
prev_irq1_off       dw 0
prev_irq1_seg       dw 0
key_held_buf        times 128 db 0
key_last_buf        times 128 db 0

; ---- timer ----
prev_irq0_off       dw 0
prev_irq0_seg       dw 0
sys_ticks           dw 0
prev_frame_tick     dw 0
pit_chain_acc       dw 0
sec_tick_acc        dw 0
stage_clock         dw STAGE_SECONDS
clock_halted        db 0

; ---- hero data ----
plr_x               dw 32
plr_sub_x           db 0
plr_y               dw 160
plr_sub_y           db 0
plr_vx              dw 0
plr_vy              dw 0
plr_prev_y          dw 160
plr_grounded        db 1
plr_dir             db 0
plr_anim_state      db 0
plr_power_tier      db 0
plr_vitality        db 1
plr_mercy_cnt       dw 0
combo_hits          db 0
leap_btn_held       db 0
plr_in_leap         db 0                ; 1 = current upward speed came from a real jump
plr_is_dead         db 0
goal_reached        db 0
goal_hit_row        db 0
tile_bumped         db 0
bumped_col          dw 0
bumped_row          dw 0
clear_step          db 0
plr_hidden          db 0
view_px_x           dw 0
view_px_y           dw 0
blit_opts           dw 0

; ---- score / lives ----
plr_lives           db 3
coin_tally          db 0
pts_low             dw 0
pts_high            dw 0
clock_reward        dw 0
pts_ascii           db "000000", 0
lives_ascii         db "3"
vitality_ascii      db "1"

pole_score_lut      dw 5000, 5000, 5000, 5000, 2000, 800, 400, 400, 100, 100, 100, 100
combo_score_lut     dw 100, 200, 400, 500, 800, 1000, 2000, 4000, 5000, 8000

; ---- game state ----
curr_phase          db PHASE_MENU
title_cursor        db 0
phase_delay_cnt     dw 0

phase_handlers      dw StateTitle, StatePlaying, StatePaused, StateDying
                    dw StateLifeLost, StateWin, StateComplete, StateGameOver

; ---- texts ----
str_game_name       db "SUPER MARIO", 0
str_sub_name        db "ENGINE", 0
str_opt_play        db "START GAME", 0
str_opt_quit        db "EXIT", 0
str_credits         db "M BILAL - HASSAN ANJUM", 0
str_hold_hdr        db "PAUSED", 0
str_hold_hint       db "PRESS P TO RESUME", 0
str_stage_hdr       db "WORLD 1-1", 0
str_rem_lives       db "LIVES LEFT", 0
str_stage_clear     db "LEVEL COMPLETE", 0
str_rem_time        db "TIME LEFT", 0
str_time_pts        db "TIME BONUS", 0
str_total_pts       db "FINAL SCORE", 0
str_next_prompt     db "PRESS ENTER TO CONTINUE", 0
str_defeat_hdr      db "GAME OVER", 0
str_menu_prompt     db "PRESS ENTER FOR TITLE", 0
hud_lbl_pts         db "SCORE", 0
hud_lbl_coins       db "COINS", 0
hud_lbl_stage       db "WORLD", 0
hud_lbl_clock       db "TIME", 0
hud_lbl_lives       db "LIVES", 0
hud_lbl_hp          db "HEALTH", 0
hud_val_stage       db "1-1", 0

; ---- enemies: one record = 16 bytes ----
%macro SPAWN_FOE 3
    db  %1, MODE_DORMANT
    dw  %2
    db  0, 1
    dw  %3
    db  0, 0
    dw  0
    db  0, 0
    dw  0
%endmacro

foe_spawn_list:
    SPAWN_FOE KIND_WALKER, 288, 144
    SPAWN_FOE KIND_WALKER, 416, 144
    SPAWN_FOE KIND_WALKER, 448, 144
    SPAWN_FOE KIND_TURTLE, 608, 144
    SPAWN_FOE KIND_WALKER, 752, 144
    SPAWN_FOE KIND_TURTLE, 720, 144
    times 2*FOE_STRIDE db 0

foe_pool            times FOE_SLOTS*FOE_STRIDE db 0
item_pool           times ITEM_SLOTS*ITEM_STRIDE db 0

cell_pal_lut        db 9, 6, 4, 14, 14, 8, 2, 2, 10, 10, 7, 15, 15, 8, 0

base_grid_data:
    db "0000000000","0000000000","0000000000","0000000000","0000000000","0000000000"
    db "0000000000","0000000000","0000000000","0000000000","0000000000","0000000000"
    db "0000000000","0000000000","0000000000","0000000000","0000000000","000000<000"
    db "0000000000","0000000000","0000000000","0000000000","0000000000","000000<000"
    db "0000000000","0000000000","0000000000","0000000000","0000000000","000000<000"
    db "0000000000","0000000000","0000000000","00;;;00000","0000000000","000000<000"
    db "0000000000","4000232320","0000000000","0000000024","2320000000","0:0000<000"
    db "0000000000","0000000000","00;;;00000","0000006700","0000000000","::0000<0=="
    db "00000;;000","0000000000","0000000000","6700008900","00;;00000:","::0000<0=="
    db "0000000000","0000000000","0000000000","8900008900","00000000::","::0000:0>="
    times 22 db '1'
    times 3  db '0'
    times 17 db '1'
    times 2  db '0'
    times 16 db '1'
    times 22 db '1'
    times 3  db '0'
    times 17 db '1'
    times 2  db '0'
    times 16 db '1'

live_grid_data      times GRID_BYTES db 0

bmp_heart_icon:     db 066h, 0FFh, 0FFh, 0FFh, 07Eh, 03Ch, 018h, 000h

bmp_charset:
    db 070h,088h,098h,0A8h,0C8h,088h,070h,000h   ; 0
    db 020h,060h,020h,020h,020h,020h,070h,000h   ; 1
    db 070h,088h,008h,010h,020h,040h,0F8h,000h   ; 2
    db 0F0h,008h,008h,070h,008h,008h,0F0h,000h   ; 3
    db 010h,030h,050h,090h,0F8h,010h,010h,000h   ; 4
    db 0F8h,080h,0F0h,008h,008h,088h,070h,000h   ; 5
    db 030h,040h,080h,0F0h,088h,088h,070h,000h   ; 6
    db 0F8h,008h,010h,020h,040h,040h,040h,000h   ; 7
    db 070h,088h,088h,070h,088h,088h,070h,000h   ; 8
    db 070h,088h,088h,078h,008h,010h,060h,000h   ; 9
    db 070h,088h,088h,0F8h,088h,088h,088h,000h   ; A
    db 0F0h,088h,088h,0F0h,088h,088h,0F0h,000h   ; B
    db 070h,088h,080h,080h,080h,088h,070h,000h   ; C
    db 0E0h,090h,088h,088h,088h,090h,0E0h,000h   ; D
    db 0F8h,080h,080h,0F0h,080h,080h,0F8h,000h   ; E
    db 0F8h,080h,080h,0F0h,080h,080h,080h,000h   ; F
    db 070h,088h,080h,0B8h,088h,088h,078h,000h   ; G
    db 088h,088h,088h,0F8h,088h,088h,088h,000h   ; H
    db 070h,020h,020h,020h,020h,020h,070h,000h   ; I
    db 038h,010h,010h,010h,010h,090h,060h,000h   ; J
    db 088h,090h,0A0h,0C0h,0A0h,090h,088h,000h   ; K
    db 080h,080h,080h,080h,080h,080h,0F8h,000h   ; L
    db 088h,0D8h,0A8h,0A8h,088h,088h,088h,000h   ; M
    db 088h,0C8h,0A8h,098h,088h,088h,088h,000h   ; N
    db 070h,088h,088h,088h,088h,088h,070h,000h   ; O
    db 0F0h,088h,088h,0F0h,080h,080h,080h,000h   ; P
    db 070h,088h,088h,088h,0A8h,090h,068h,000h   ; Q
    db 0F0h,088h,088h,0F0h,0A0h,090h,088h,000h   ; R
    db 078h,080h,080h,070h,008h,008h,0F0h,000h   ; S
    db 0F8h,020h,020h,020h,020h,020h,020h,000h   ; T
    db 088h,088h,088h,088h,088h,088h,070h,000h   ; U
    db 088h,088h,088h,088h,088h,050h,020h,000h   ; V
    db 088h,088h,088h,0A8h,0A8h,0D8h,088h,000h   ; W
    db 088h,088h,050h,020h,050h,088h,088h,000h   ; X
    db 088h,088h,050h,020h,020h,020h,020h,000h   ; Y
    db 0F8h,008h,010h,020h,040h,080h,0F8h,000h   ; Z
    db 000h,000h,000h,0F8h,000h,000h,000h,000h   ; -
    db 000h,000h,000h,000h,000h,000h,000h,000h   ; blank

gfx_player:
    db "0000CCCCCC000000"
    db "000CCCCCCCCCC000"
    db "000666EEE6E00000"
    db "00666E6EEE6EEE00"
    db "00666EE6EEE6EEE0"
    db "0000EEEEEEE66600"
    db "000000EEEEEEE000"
    db "00CC1CCCCC000000"
    db "0CCC11CC11CCC000"
    db "CCCC1111111CCCC0"
    db "EEC1E1111E1CEE00"
    db "EEE111111111EEE0"
    db "EE1111111111EE00"
    db "0011110000111100"
    db "0666600000066600"
    db "6666600000066660"

gfx_walker:
    db "0000006666000000"
    db "0000666666660000"
    db "0006666666666000"
    db "0066666666666600"
    db "0666FF6666FF6660"
    db "0666666666666660"
    db "0066666666666600"
    db "0000EEEEEEEE0000"
    db "000EEEEEEEEEE000"
    db "000EEEEEEEEEE000"
    db "0000EEEEEEEE0000"
    db "0000066666600000"
    db "0888888008888880"
    db "0888888008888880"
    db "0000000000000000"
    db "0000000000000000"

gfx_walker_flat:
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000066666600000"
    db "0006666666666000"
    db "0066FF6666FF6600"
    db "0666666666666660"
    db "0000EEEEEEEE0000"
    db "0888888008888880"

gfx_turtle:
    db "0000000AA0000000"
    db "000000AAAA000000"
    db "000000AFFA000000"
    db "000000AAAA000000"
    db "0000000EE0000000"
    db "000002AAAA200000"
    db "00002AAAAAA20000"
    db "0002AA2AA2AA2000"
    db "0002AAAAAAAA2000"
    db "0002AA2AA2AA2000"
    db "00002AAAAAA20000"
    db "0000022222200000"
    db "000000EEEE000000"
    db "00000EEEEEE00000"
    db "0000EE0000EE0000"
    db "0000EE0000EE0000"

gfx_carapace:
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000022222200000"
    db "0002AAAAAAAA2000"
    db "002AA2AAAA2AA200"
    db "002AAAAAAAAAA200"
    db "00FFFFFFFFFFFF00"
    db "000FFFFFFFFFF000"
    db "0000FFFFFFFF0000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"

gfx_coin:
    db "0000000000000000"
    db "0000006666000000"
    db "000006EEEE600000"
    db "00006FEEEEE60000"
    db "0006FEEEEEEE6000"
    db "0006FEE66EEE6000"
    db "0006FEE66EEE6000"
    db "0006EEE66EEE6000"
    db "0006EEE66EEE6000"
    db "0006EEE66EEE6000"
    db "0006EEE66EEE6000"
    db "0006EEEEEEEE6000"
    db "00006EEEEEE60000"
    db "000006EEEE600000"
    db "0000006666000000"
    db "0000000000000000"

gfx_powerup:
    db "00000CCCCCC00000"
    db "0000CCFFFFCCC000"
    db "000CCFFFFFFCCC00"
    db "00CCCFFFFFFCCCC0"
    db "00CCCCFFFFCCCCC0"
    db "00CFFCCCCCCFFCC0"
    db "00FFFCCCCCCFFFC0"
    db "00CFFCCCCCCFFCC0"
    db "000CCCCCCCCCC000"
    db "0000FFFFFFFF0000"
    db "000FF8FFFF8FF000"
    db "000FFFFFFFFFF000"
    db "0000FFFFFFFF0000"
    db "0000000000000000"
    db "0000000000000000"
    db "0000000000000000"


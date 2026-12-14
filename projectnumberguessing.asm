; =====================================================================
;  NUMBER GUESSING WITH HINTS  -  COAL Semester Project (8086, emu8086)
;  The computer picks a secret number 1..100 (LCG random generator).
;  The player types a guess, the game says HIGH or LOW, and the number of
;  attempts is kept in a sorted "best attempts" table (fewest first).
;
;  Keys: 0-9 type digits | ENTER submit | BACKSPACE erase | ESC quit
;  Video memory: B800h (80 x 25 text mode), 2 bytes per cell
;  Cell offset = (row*80 + col) * 2   ->  row*80 = row*64 + row*16
; =====================================================================
.model small
.stack 100h

MAXTRIES equ 7            ; tries per game
DLY_OUT  equ 40           ; Delay: outer loop count  (nested loop, R4)
DLY_IN   equ 20           ; Delay: inner loop count

; ---------- macro: print a '$' string at row,col with attribute -------
SHOWSTR macro row, col, attr, txt
    mov ax, row
    push ax
    mov ax, col
    push ax
    mov ax, attr
    push ax
    mov ax, offset txt
    push ax
    call PrintString
endm

.data
; ---- game state (R2: everything lives in the data segment) ----------
secret   dw 0             ; the number to find (1..100)
guess    dw 0             ; last submitted guess
inputVal dw 0             ; number typed so far
inputLen db 0             ; how many digits typed (0..3)
attempts db 0             ; guesses used in this game
lowB     dw 1             ; known lower bound (shown to the player)
highB    dw 100           ; known upper bound
won      db 0             ; 1 = player won, 0 = out of tries
seed     dw 1234h         ; random generator state
bestAttempts dw 99,99,99,99,99   ; leaderboard, 99 = empty slot

; ---- text -----------------------------------------------------------
lblAttempt db 'ATTEMPT:$'
lblRange   db 'RANGE:$'
msgMinus   db '-$'
msgDash    db '--$'
msgTitle   db 'NUMBER GUESSING$'
msgRule1   db 'I will pick a secret number from 1 to 100.$'
msgRule2   db 'You get 7 tries. I will say HIGH or LOW.$'
msgRule3   db 'Fewest attempts make the best-score table.$'
msgKeys    db 'ENTER = submit   BACKSPACE = erase   ESC = quit$'
msgAny     db 'Press any key to start$'
msgPick    db 'I am thinking of a number from 1 to 100.$'
msgGuess   db 'Your guess:$'
msgLast    db 'Last guess:$'
msgThink   db 'Picking a secret number...$'
msgHigh    db 'Too HIGH! Try a smaller number.$'
msgLow     db 'Too LOW! Try a bigger number.$'
msgBad     db 'Please enter 1 to 100 only.$'
msgWin     db 'YOU WIN!$'
msgLose    db 'GAME OVER - OUT OF TRIES$'
msgNum     db 'The number was:$'
msgUsed    db 'Attempts used:$'
msgBest    db 'BEST ATTEMPTS (fewest first)$'
msgAgain   db 'Press R to play again, any other key to exit$'

.code
main proc
    mov ax, @data
    mov ds, ax

    mov ax, 0003h          ; set 80x25 text mode (also clears screen)
    int 10h
    mov ah, 01h            ; hide the cursor
    mov cx, 2000h
    int 10h

    call TitleScreen       ; waits for a key (waiting time = random seed)

; ------------------------- NEW GAME STATE -----------------------------
NewGame:
    mov ax, 0003h
    int 10h
    mov ah, 01h
    mov cx, 2000h
    int 10h
    call ResetGame
    call DrawGameScreen
    SHOWSTR 12, 25, 0Dh, msgThink
    call Delay             ; nested-loop pause while "thinking"
    call NextRandom        ; AX = 1..100
    mov secret, ax
    call ClearHint
    call UpdateHUD
    call DrawInput

; ------------------------- MAIN LOOP (R4) -----------------------------
GuessLoop:
    mov ah, 00h
    int 16h                ; wait for a key: AL = ASCII code (R7)
    cmp al, 27             ; ESC ?
    jne gl_notesc
    jmp QuitGame           ; unconditional JMP = change of state (R4)
gl_notesc:
    cmp al, 13             ; ENTER ?
    jne gl_notenter
    jmp SubmitGuess
gl_notenter:
    cmp al, 8              ; BACKSPACE ?
    jne gl_notbs
    jmp DoBackspace
gl_notbs:
    cmp al, '0'
    jb GuessLoop           ; UNSIGNED: ASCII code below '0' -> not a digit
    cmp al, '9'
    ja GuessLoop           ; UNSIGNED: ASCII code above '9' -> not a digit
    cmp inputLen, 3
    jae GuessLoop          ; UNSIGNED: already 3 digits typed
    sub al, '0'            ; ASCII digit -> value 0..9
    mov ah, 0
    mov bx, ax
    mov ax, inputVal
    mov cx, 10
    mul cx                 ; inputVal * 10
    add ax, bx             ; + new digit
    mov inputVal, ax
    inc inputLen
    mov ax, 10             ; echo ONLY the new digit (row 10, column 36 + length)
    push ax
    mov al, inputLen
    mov ah, 0
    add ax, 36
    push ax
    mov ah, 0Fh            ; white on black
    mov al, bl             ; the digit value 0..9
    add al, '0'            ; value -> ASCII
    push ax
    call PutChar
    jmp GuessLoop

DoBackspace:
    cmp inputLen, 0
    jne bs_do
    jmp GuessLoop
bs_do:
    mov ax, inputVal
    xor dx, dx
    mov bx, 10
    div bx                 ; remove the last digit
    mov inputVal, ax
    dec inputLen
    mov ax, 10             ; blank ONLY the last typed cell (column 37 + length)
    push ax
    mov al, inputLen
    mov ah, 0
    add ax, 37
    push ax
    mov ax, 0720h
    push ax
    call PutChar
    jmp GuessLoop

SubmitGuess:
    cmp inputLen, 0
    jne sg_have
    jmp GuessLoop          ; nothing typed yet
sg_have:
    mov ax, inputVal
    cmp ax, 1
    jb sg_bad              ; UNSIGNED: below 1 -> invalid
    cmp ax, 100
    ja sg_bad              ; UNSIGNED: above 100 -> invalid
    mov guess, ax
    inc attempts
    mov ax, guess
    cmp ax, secret
    jg sg_high             ; SIGNED: guess > secret (guess - secret is positive)
    jl sg_low              ; SIGNED: guess < secret (guess - secret is negative)
    jmp WinState           ; equal: the player found it

sg_high:
    mov ax, guess
    dec ax                 ; the secret is at most guess - 1
    cmp ax, highB
    jae sg_hmsg            ; UNSIGNED: keep the smaller upper bound
    mov highB, ax
sg_hmsg:
    mov ax, 0Ch            ; red
    push ax
    mov ax, offset msgHigh
    push ax
    call ShowHint
    jmp sg_next

sg_low:
    mov ax, guess
    inc ax                 ; the secret is at least guess + 1
    cmp ax, lowB
    jbe sg_lmsg            ; UNSIGNED: keep the larger lower bound
    mov lowB, ax
sg_lmsg:
    mov ax, 0Eh            ; yellow
    push ax
    mov ax, offset msgLow
    push ax
    call ShowHint
    jmp sg_next

sg_bad:
    mov ax, 0Dh            ; magenta
    push ax
    mov ax, offset msgBad
    push ax
    call ShowHint
    mov inputVal, 0
    mov inputLen, 0
    call DrawInput
    jmp GuessLoop

sg_next:
    cmp attempts, MAXTRIES
    jb sg_continue         ; UNSIGNED: attempts is a count, still tries left
    jmp LoseState
sg_continue:
    mov inputVal, 0
    mov inputLen, 0
    call DrawInput
    call UpdateHUD
    jmp GuessLoop

; ------------------------- END OF GAME STATES -------------------------
WinState:
    mov won, 1
    mov al, attempts
    mov ah, 0
    mov bx, offset bestAttempts
    add bx, 8              ; register-indirect: worst entry (index 4)
    cmp ax, [bx]
    jae ws_sort            ; UNSIGNED: not better than the worst entry
    mov [bx], ax           ; replace the worst entry with our attempts
ws_sort:
    call SortScores        ; bubble sort, fewest attempts first (R5)
    jmp ShowEnd
LoseState:
    mov won, 0
ShowEnd:
    call EndScreen
    mov ah, 00h
    int 16h
    cmp al, 'r'
    je again
    cmp al, 'R'
    je again
    jmp QuitGame
again:
    jmp NewGame            ; play again

QuitGame:
    mov ah, 4Ch
    int 21h
main endp

; =====================================================================
;  PutChar  (row, col, attr:char pushed in that order)  RET 6
;  Writes one cell straight into video memory at B800h  (R1, R6)
; =====================================================================
PutChar proc
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push es
    mov ax, 0B800h
    mov es, ax
    mov ax, [bp+8]          ; row
    mov bx, ax
    mov cl, 6
    shl ax, cl              ; row * 64
    mov cl, 4
    shl bx, cl              ; row * 16
    add ax, bx              ; row * 80
    add ax, [bp+6]          ; + column
    shl ax, 1               ; * 2 bytes per cell
    mov bx, ax
    mov ax, [bp+4]          ; attribute (high) : character (low)
    mov es:[bx], ax
    pop es
    pop cx
    pop bx
    pop ax
    pop bp
    ret 6
PutChar endp

; =====================================================================
;  PrintNumber (row, col, value)  RET 6   - unsigned decimal (R7)
;  Local variable [bp-2] = video offset of the next digit (writes to B800h)
; =====================================================================
PrintNumber proc
    push bp
    mov bp, sp
    sub sp, 2
    push ax
    push bx
    push cx
    push dx
    push di
    push es
    mov ax, 0B800h
    mov es, ax
    mov ax, [bp+8]          ; row
    mov bx, ax
    mov cl, 6
    shl ax, cl              ; row * 64
    mov cl, 4
    shl bx, cl              ; row * 16
    add ax, bx              ; row * 80
    add ax, [bp+6]          ; + column
    shl ax, 1               ; * 2 bytes per cell
    mov [bp-2], ax          ; local: video offset of the next digit
    mov ax, [bp+4]          ; the value
    mov bx, 10
    xor cx, cx              ; digit counter
nextdigit:
    xor dx, dx
    div bx                  ; AX = quotient, DX = remainder (digit)
    push dx
    inc cx
    cmp ax, 0
    jne nextdigit
printdigit:
    pop dx
    add dl, '0'             ; digit -> ASCII
    mov dh, 0Fh             ; white on black
    mov di, [bp-2]
    mov es:[di], dx         ; write attribute:character to B800h
    add word ptr [bp-2], 2
    loop printdigit
    pop es
    pop di
    pop dx
    pop cx
    pop bx
    pop ax
    mov sp, bp
    pop bp
    ret 6
PrintNumber endp

; =====================================================================
;  ShowNum (row, col, value)  RET 6
;  Clears 3 cells, then prints the number (so 100 -> 50 leaves no '0')
; =====================================================================
ShowNum proc
    push bp
    mov bp, sp
    push ax
    push word ptr [bp+8]
    push word ptr [bp+6]
    mov ax, 3
    push ax
    mov ax, 0720h
    push ax
    call DrawHLine
    push word ptr [bp+8]
    push word ptr [bp+6]
    push word ptr [bp+4]
    call PrintNumber
    pop ax
    pop bp
    ret 6
ShowNum endp

; =====================================================================
;  PrintString (row, col, attr, offset)  RET 8
;  Prints a '$' terminated string straight into B800h (offset computed
;  once). Register-indirect [si]; local variable [bp-2] = video offset
; =====================================================================
PrintString proc
    push bp
    mov bp, sp
    sub sp, 2
    push ax
    push bx
    push cx
    push si
    push di
    push es
    mov ax, 0B800h
    mov es, ax
    mov ax, [bp+10]         ; row
    mov bx, ax
    mov cl, 6
    shl ax, cl              ; row * 64
    mov cl, 4
    shl bx, cl              ; row * 16
    add ax, bx              ; row * 80
    add ax, [bp+8]          ; + column
    shl ax, 1               ; * 2 bytes per cell
    mov [bp-2], ax          ; local: video offset of the next cell
    mov si, [bp+4]          ; register-indirect: walk the string
    mov ah, [bp+6]          ; attribute stays in AH
ps_next:
    mov al, [si]
    cmp al, '$'
    je ps_done
    mov di, [bp-2]
    mov es:[di], ax         ; write attribute:character to B800h
    add word ptr [bp-2], 2
    inc si
    jmp ps_next
ps_done:
    pop es
    pop di
    pop si
    pop cx
    pop bx
    pop ax
    mov sp, bp
    pop bp
    ret 8
PrintString endp

; =====================================================================
;  DrawHLine (row, col, length, attr:char)  RET 8
;  Offset computed once, then REP STOSW fills the line
; =====================================================================
DrawHLine proc
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push di
    push es
    mov ax, 0B800h
    mov es, ax
    mov ax, [bp+10]         ; row
    mov bx, ax
    mov cl, 6
    shl ax, cl              ; row * 64
    mov cl, 4
    shl bx, cl              ; row * 16
    add ax, bx              ; row * 80
    add ax, [bp+8]          ; + column
    shl ax, 1               ; * 2 bytes per cell
    mov di, ax
    mov cx, [bp+6]          ; number of cells
    mov ax, [bp+4]          ; attribute:character
    cld
    rep stosw               ; ES:[DI] = AX, CX times
    pop es
    pop di
    pop cx
    pop bx
    pop ax
    pop bp
    ret 8
DrawHLine endp

; =====================================================================
;  DrawVLine (row, col, length, attr:char)  RET 8
;  Each next cell is 160 bytes (one row) further
; =====================================================================
DrawVLine proc
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push di
    push es
    mov ax, 0B800h
    mov es, ax
    mov ax, [bp+10]         ; row
    mov bx, ax
    mov cl, 6
    shl ax, cl              ; row * 64
    mov cl, 4
    shl bx, cl              ; row * 16
    add ax, bx              ; row * 80
    add ax, [bp+8]          ; + column
    shl ax, 1               ; * 2 bytes per cell
    mov di, ax
    mov cx, [bp+6]          ; number of rows
    mov ax, [bp+4]          ; attribute:character
dv_loop:
    mov es:[di], ax
    add di, 160             ; next row = 80 cells * 2 bytes
    loop dv_loop
    pop es
    pop di
    pop cx
    pop bx
    pop ax
    pop bp
    ret 8
DrawVLine endp

; =====================================================================
;  DrawBox (top, left, bottom, right, attr)  RET 10
;  Double-line box using extended ASCII characters
; =====================================================================
DrawBox proc
    push bp
    mov bp, sp
    push ax
    push bx
    push dx
    mov dh, [bp+4]          ; attribute
    mov dl, 0CDh            ; horizontal bar
    mov ax, [bp+6]
    sub ax, [bp+10]
    inc ax                  ; length = right - left + 1
    push word ptr [bp+12]
    push word ptr [bp+10]
    push ax
    push dx
    call DrawHLine          ; top edge
    push word ptr [bp+8]
    push word ptr [bp+10]
    push ax
    push dx
    call DrawHLine          ; bottom edge
    mov dl, 0BAh            ; vertical bar
    mov bx, [bp+12]
    inc bx                  ; first row = top + 1
    mov ax, [bp+8]
    sub ax, [bp+12]
    dec ax                  ; length = bottom - top - 1
    push bx
    push word ptr [bp+10]
    push ax
    push dx
    call DrawVLine          ; left edge
    push bx
    push word ptr [bp+6]
    push ax
    push dx
    call DrawVLine          ; right edge
    mov dl, 0C9h            ; corners
    push word ptr [bp+12]
    push word ptr [bp+10]
    push dx
    call PutChar
    mov dl, 0BBh
    push word ptr [bp+12]
    push word ptr [bp+6]
    push dx
    call PutChar
    mov dl, 0C8h
    push word ptr [bp+8]
    push word ptr [bp+10]
    push dx
    call PutChar
    mov dl, 0BCh
    push word ptr [bp+8]
    push word ptr [bp+6]
    push dx
    call PutChar
    pop dx
    pop bx
    pop ax
    pop bp
    ret 10
DrawBox endp

; =====================================================================
;  NextRandom : seed = seed*25173 + 13849 ; returns 1..100 in AX
; =====================================================================
NextRandom proc
    push bx
    push dx
    mov ax, seed
    mov dx, 25173
    mul dx                  ; DX:AX = AX * 25173, we keep AX
    add ax, 13849
    mov seed, ax
    xor dx, dx
    mov bx, 100
    div bx                  ; DX = seed mod 100  (0..99)
    mov ax, dx
    inc ax                  ; 1..100
    pop dx
    pop bx
    ret
NextRandom endp

; =====================================================================
;  ResetGame : start values for a new round
; =====================================================================
ResetGame proc
    mov attempts, 0
    mov inputVal, 0
    mov inputLen, 0
    mov guess, 0
    mov lowB, 1
    mov highB, 100
    mov won, 0
    ret
ResetGame endp

; =====================================================================
;  ClearHint : blanks the hint line (row 12, columns 25..56)
; =====================================================================
ClearHint proc
    push ax
    mov ax, 12
    push ax
    mov ax, 25
    push ax
    mov ax, 32
    push ax
    mov ax, 0720h
    push ax
    call DrawHLine
    pop ax
    ret
ClearHint endp

; =====================================================================
;  ShowHint (attr, offset of message)  RET 4
; =====================================================================
ShowHint proc
    push bp
    mov bp, sp
    push ax
    call ClearHint
    mov ax, 12
    push ax
    mov ax, 25
    push ax
    push word ptr [bp+6]    ; attribute
    push word ptr [bp+4]    ; message offset
    call PrintString
    pop ax
    pop bp
    ret 4
ShowHint endp

; =====================================================================
;  DrawInput : shows the digits typed so far (row 10, column 37)
; =====================================================================
DrawInput proc
    push ax
    cmp inputLen, 0
    jne di_show
    mov ax, 10              ; nothing typed: blank the field
    push ax
    mov ax, 37
    push ax
    mov ax, 3
    push ax
    mov ax, 0720h
    push ax
    call DrawHLine
    jmp di_done
di_show:
    mov ax, 10
    push ax
    mov ax, 37
    push ax
    push inputVal
    call ShowNum
di_done:
    pop ax
    ret
DrawInput endp

; =====================================================================
;  UpdateHUD : attempts, range, last guess
; =====================================================================
UpdateHUD proc
    push ax
    mov ax, 0               ; attempts used (row 0, column 11)
    push ax
    mov ax, 11
    push ax
    mov al, attempts
    mov ah, 0
    push ax
    call PrintNumber
    mov ax, 0               ; lower bound
    push ax
    mov ax, 37
    push ax
    push lowB
    call ShowNum
    mov ax, 0               ; upper bound
    push ax
    mov ax, 43
    push ax
    push highB
    call ShowNum
    cmp attempts, 0
    je uh_done              ; no guess yet
    mov ax, 14              ; last guess
    push ax
    mov ax, 37
    push ax
    push guess
    call ShowNum
uh_done:
    pop ax
    ret
UpdateHUD endp

; =====================================================================
;  DrawGameScreen : box, labels and instructions
; =====================================================================
DrawGameScreen proc
    push ax
    mov ax, 3
    push ax
    mov ax, 15
    push ax
    mov ax, 21
    push ax
    mov ax, 64
    push ax
    mov ax, 0Bh
    push ax
    call DrawBox
    SHOWSTR 0, 2, 0Eh, lblAttempt
    mov ax, 0               ; the '/' and the maximum: ATTEMPT: n/7
    push ax
    mov ax, 12
    push ax
    mov ax, 0F2Fh
    push ax
    call PutChar
    mov ax, 0
    push ax
    mov ax, 13
    push ax
    mov ax, MAXTRIES
    push ax
    call PrintNumber
    SHOWSTR 0, 30, 0Eh, lblRange
    SHOWSTR 0, 41, 0Fh, msgMinus
    SHOWSTR 5, 32, 0Eh, msgTitle
    SHOWSTR 8, 20, 0Fh, msgPick
    SHOWSTR 10, 25, 0Fh, msgGuess
    SHOWSTR 14, 25, 0Fh, msgLast
    SHOWSTR 18, 17, 0Ah, msgKeys
    pop ax
    ret
DrawGameScreen endp

; =====================================================================
;  Delay : nested loops (outer x inner)  (R4)
; =====================================================================
Delay proc
    push cx
    mov cx, DLY_OUT
dl_outer:
    push cx                 ; keep the outer counter
    mov cx, DLY_IN
dl_inner:
    loop dl_inner
    pop cx
    loop dl_outer
    pop cx
    ret
Delay endp

; =====================================================================
;  SortScores : bubble sort of 5 words, SMALLEST first (R5)
; =====================================================================
SortScores proc
    push ax
    push bx
    push cx
    push si
    mov cx, 4               ; passes = count - 1
outer:
    push cx
    mov si, offset bestAttempts
inner:
    mov ax, [si]
    cmp ax, [si+2]
    jbe noswap              ; UNSIGNED: left <= right, already in order
    xchg ax, [si+2]         ; swap the pair
    mov [si], ax
noswap:
    add si, 2
    loop inner
    pop cx
    loop outer
    pop si
    pop cx
    pop bx
    pop ax
    ret
SortScores endp

; =====================================================================
;  TitleScreen : box, rules, waits for a key.
;  Counts while waiting, so the seed differs every run.
; =====================================================================
TitleScreen proc
    push ax
    mov ax, 3
    push ax
    mov ax, 10
    push ax
    mov ax, 20
    push ax
    mov ax, 69
    push ax
    mov ax, 0Bh
    push ax
    call DrawBox
    SHOWSTR 6, 32, 0Eh, msgTitle
    SHOWSTR 9, 18, 0Fh, msgRule1
    SHOWSTR 11, 20, 0Fh, msgRule2
    SHOWSTR 13, 19, 0Fh, msgRule3
    SHOWSTR 15, 16, 0Ah, msgKeys
    SHOWSTR 18, 29, 0Ah, msgAny
ts_wait:
    inc seed                ; random seed from waiting time
    mov ah, 01h
    int 16h
    jz ts_wait
    mov ah, 00h
    int 16h
    pop ax
    ret
TitleScreen endp

; =====================================================================
;  EndScreen : result box, secret, attempts, sorted best-attempts table
; =====================================================================
EndScreen proc
    push ax
    push bx
    push cx
    push si
    mov ax, 0003h           ; clear the screen
    int 10h
    mov ah, 01h
    mov cx, 2000h
    int 10h
    mov bx, 0Ch             ; red box
    cmp won, 1
    jne es_box
    mov bx, 0Ah             ; green box
es_box:
    mov ax, 2
    push ax
    mov ax, 15
    push ax
    mov ax, 22
    push ax
    mov ax, 64
    push ax
    push bx
    call DrawBox
    cmp won, 1
    je es_wintxt
    SHOWSTR 4, 27, 0Ch, msgLose
    jmp es_cont
es_wintxt:
    SHOWSTR 4, 36, 0Ah, msgWin
es_cont:
    SHOWSTR 6, 26, 0Fh, msgNum
    mov ax, 6
    push ax
    mov ax, 42
    push ax
    push secret
    call ShowNum
    SHOWSTR 8, 26, 0Fh, msgUsed
    mov ax, 8
    push ax
    mov ax, 42
    push ax
    mov al, attempts
    mov ah, 0
    push ax
    call ShowNum
    SHOWSTR 10, 26, 0Eh, msgBest
    mov cx, 5
    mov si, 0
    mov bx, 12              ; first table row
et2_loop:
    push bx                 ; rank number
    mov ax, 30
    push ax
    mov ax, si
    shr ax, 1
    inc ax
    push ax
    call PrintNumber
    push bx                 ; the dot
    mov ax, 31
    push ax
    mov ax, 0F2Eh
    push ax
    call PutChar
    mov ax, bestAttempts[si]    ; indexed addressing
    cmp ax, 99
    jne et2_num
    push bx                 ; empty slot -> "--"
    mov ax, 34
    push ax
    mov ax, 0Fh
    push ax
    mov ax, offset msgDash
    push ax
    call PrintString
    jmp et2_next
et2_num:
    push bx
    mov ax, 34
    push ax
    push bestAttempts[si]
    call PrintNumber
et2_next:
    inc bx
    add si, 2
    loop et2_loop
    SHOWSTR 19, 18, 0Ah, msgAgain
    pop si
    pop cx
    pop bx
    pop ax
    ret
EndScreen endp

end main

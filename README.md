# ivshmem

QEMU `ivshmem-doorbell` Inter-VM Shared Memory & Peer Doorbell IP (`RegIf` APB4 slave).

## Features

- Standard QEMU IVSHMEM registers (`INTRMASK`, `INTRSTATUS`, `IVPOSITION`, `DOORBELL`).
- Parameterized multi-peer vector interrupts (`peers: 2..4`, `Bit#(peers) irq`) and mapped shared memory window (`shmWords: 16..32` words at `0x100..`).

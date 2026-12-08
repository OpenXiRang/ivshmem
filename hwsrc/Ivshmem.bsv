package Ivshmem;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import IvshmemRegs::*;

typedef struct {
  Bit#(1) reserved;
} IvshmemCfg;

interface IvshmemIfc#(numeric type aw, numeric type dw, numeric type peers, numeric type shmWords);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bit#(peers) irq;
endinterface

module mkIvshmem#(IvshmemCfg cfg)(IvshmemIfc#(aw, dw, peers, shmWords))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 9, aw),
              Add#(_w0, 4, dw), Add#(_w1, 32, dw),
              Add#(_idx, TLog#(shmWords), 32), Add#(_pidx, TLog#(peers), 32));

  IvshmemRegsIfc#(aw, dw, peers) r <- mkIvshmemRegs;

  Integer nPeers = valueOf(peers);
  Integer nShm   = valueOf(shmWords);

  Vector#(peers, Reg#(Bit#(16))) peerVec <- replicateM(mkConfigReg(0));
  Vector#(shmWords, Reg#(Bit#(32))) shm  <- replicateM(mkConfigReg(0));

  Vector#(peers, Bit#(32)) peerView;
  for (Integer i = 0; i < nPeers; i = i + 1)
    peerView[i] = zeroExtend(peerVec[i]);

  Bit#(32) pos32 = zeroExtend(r.ivposition);
  Bit#(TLog#(peers)) myId = truncate(pos32);
  Bit#(16) mySts = (pos32 < fromInteger(nPeers)) ? peerVec[myId] : 16'h0;

  Bit#(peers) irqVec = 0;
  for (Integer i = 0; i < nPeers; i = i + 1)
    if (peerVec[i] != 0 && r.intrmask[i] == 1'b1) irqVec[i] = 1'b1;

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) ns16 = fromInteger(nShm);
    Bit#(16) np16 = fromInteger(nPeers);
    r.arch_id_in(32'h0600_005E);
    r.cap_in({ np16, ns16 });
    r.version_in(32'h0001_0000);
    r.intrstatus_in(zeroExtend(mySts));
    r.peer_sts_in(peerView);
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(9) a = truncate(req.addr);
      if (a >= 9'h100 && a < 9'h180) begin
        Bit#(32) woff = zeroExtend(a[7:2]);
        Bit#(TLog#(shmWords)) idx = truncate(woff);
        Bool ok = (woff < fromInteger(nShm));
        if (req.write) begin
          if (ok) shm[idx] <= truncate(req.wdata);
          return RegRsp { rdata: 0, err: False };
        end else begin
          Bit#(32) rv = ok ? shm[idx] : 0;
          return RegRsp { rdata: zeroExtend(rv), err: False };
        end
      end else begin
        if (req.write) begin
          Bit#(32) v = truncate(req.wdata);
          for (Integer i = 0; i < nPeers; i = i + 1) begin
            Bit#(16) nx = peerVec[i];
            if (a == 9'h00C && v[31:16] == fromInteger(i)) begin
              Bit#(4) bitPos = v[3:0];
              nx = nx | (16'h1 << bitPos);
            end
            if (a == 9'h010 && pos32 == fromInteger(i)) begin
              nx = nx & ~v[15:0];
            end
            peerVec[i] <= nx;
          end
        end
        let rsp <- r.regs.access(req);
        return rsp;
      end
    endmethod
  endinterface

  method Bit#(peers) irq = irqVec;
endmodule

endpackage

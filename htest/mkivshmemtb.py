"""ivshmem behavior testbench: verifies SHM R/W aperture, peer doorbell vector routing, and intr_clr W1C."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
peers = int(k.get("peers", 2))
shm_words = int(k.get("shmWords", 32))

txt = f'''package Ivshmem{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Ivshmem::*;

(* synthesize *)
module mkIvshmem{label}Tb(Empty);
  IvshmemIfc#(9, 32, {peers}, {shm_words}) dut <- mkIvshmem(IvshmemCfg {{ reserved: 0 }});
  Reg#(Bit#(12)) cyc <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);

  rule tick;
    cyc <= cyc + 1;
    if (cyc > 1000) begin $display("TIMEOUT"); $finish(1); end
  endrule

  rule step (cyc >= 2 && cyc[0] == 0);
    Bool failNow = False;
    case (cyc >> 1)
      1: begin
        let x <- dut.regs.access(RegReq {{ addr: 9'h1F4, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 32'h0600_005E) begin $display("FAIL arch_id=%08h", x.rdata); failNow = True; end
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 9'h110, write: True, wdata: 32'h1234_ABCD, wstrb: 4'hF }}); // SHM write
      end
      3: begin
        let d <- dut.regs.access(RegReq {{ addr: 9'h110, write: False, wdata: 0, wstrb: 4'hF }});
        if (d.rdata != 32'h1234_ABCD) begin $display("FAIL SHM=%08h", d.rdata); failNow = True; end
      end
      4: begin
        // Ring doorbell for peer 1 vector 2
        let _ <- dut.regs.access(RegReq {{ addr: 9'h00C, write: True, wdata: 32'h0001_0002, wstrb: 4'hF }});
      end
      6: begin
        if (dut.irq[1] != 1'b1) begin $display("FAIL peer1 irq=%0b", dut.irq); failNow = True; end
        let _ <- dut.regs.access(RegReq {{ addr: 9'h008, write: True, wdata: 32'd1, wstrb: 4'hF }}); // switch IVPOSITION=1
      end
      7: begin
        let s <- dut.regs.access(RegReq {{ addr: 9'h004, write: False, wdata: 0, wstrb: 4'hF }});
        if (s.rdata != 32'h0004) begin $display("FAIL intrstatus=%08h", s.rdata); failNow = True; end
      end
      8: begin
        let _ <- dut.regs.access(RegReq {{ addr: 9'h010, write: True, wdata: 32'h4, wstrb: 4'hF }}); // intr_clr
      end
      10: begin
        if (dut.irq != 0) begin $display("FAIL intr_clr"); failNow = True; end
        if (bad || failNow) $finish(1);
        $display("PASS ivshmem");
        $finish(0);
      end
    endcase
    if (failNow) bad <= True;
  endrule
endmodule
endpackage
'''
(out / f"Ivshmem{label}Tb.bsv").write_text(txt, encoding="utf-8")

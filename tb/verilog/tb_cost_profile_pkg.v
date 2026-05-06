`timescale 1ns/1ps
`include "cost_profile_pkg.vh"

// tb_cost_profile_pkg
// -------------------
// Smoke test for rtl/cost_profile_pkg.vh.
//
// Re-runs three times under different `+define+ values to confirm:
//   1. cost_profile_pkg.vh resolves a profile under each compile setting
//   2. Derived QHAR_DEFAULT_* macros take the documented values
//   3. PERF is the fallback when no profile macro is set
//
// The intent is to fail compile/elaboration loudly if the package macros are
// renamed or the profile selection logic regresses.

module tb_cost_profile_pkg;
    integer fail;

    initial begin
        fail = 0;

        $display("tb_cost_profile_pkg PROFILE_NAME=%s PROFILE_ID=%0d PAR_MAC=%0d CONV1_PACK=%0d INPUT_ACT_LOCAL_SOURCE=%0d CONV1_WEIGHT_CACHE=%0d CONV1_WEIGHT_LOCAL_SOURCE=%0d CONV2_WEIGHT_STYLE=%s CONV1_ACC=%0d CONV2_ACC=%0d FC_ACC=%0d GAP_ACC=%0d FMAX_MHZ=%0d LATENCY_NS=%0d",
                 `QHAR_PROFILE_NAME,
                 `QHAR_PROFILE_ID,
                 `QHAR_DEFAULT_PAR_MAC,
                 `QHAR_DEFAULT_CONV1_PACK,
                 `QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE,
                 `QHAR_DEFAULT_CONV1_WEIGHT_CACHE,
                 `QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE,
                 `QHAR_DEFAULT_CONV2_WEIGHT_STYLE,
                 `QHAR_DEFAULT_CONV1_ACC_WIDTH,
                 `QHAR_DEFAULT_CONV2_ACC_WIDTH,
                 `QHAR_DEFAULT_FC_ACC_WIDTH,
                 `QHAR_DEFAULT_GAP_ACC_WIDTH,
                 `QHAR_DEFAULT_FMAX_MHZ,
                 `QHAR_LATENCY_BUDGET_NS);

        // PAR_MAC and CONV1_PACK must match for the packed Conv1 engine.
        if (`QHAR_DEFAULT_PAR_MAC !== `QHAR_DEFAULT_CONV1_PACK) begin
            $display("FAIL tb_cost_profile_pkg PAR_MAC=%0d CONV1_PACK=%0d not equal",
                     `QHAR_DEFAULT_PAR_MAC, `QHAR_DEFAULT_CONV1_PACK);
            fail = fail + 1;
        end

        `ifdef QHAR_PROFILE_COST_MIN
            if (`QHAR_PROFILE_ID !== 2) begin
                $display("FAIL tb_cost_profile_pkg COST_MIN expected ID=2 got=%0d", `QHAR_PROFILE_ID);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_PAR_MAC !== 1) begin
                $display("FAIL tb_cost_profile_pkg COST_MIN expected PAR_MAC=1 got=%0d", `QHAR_DEFAULT_PAR_MAC);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_CONV1_WEIGHT_CACHE !== 1) begin
                $display("FAIL tb_cost_profile_pkg COST_MIN expected CONV1_WEIGHT_CACHE=1 got=%0d", `QHAR_DEFAULT_CONV1_WEIGHT_CACHE);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE !== 0) begin
                $display("FAIL tb_cost_profile_pkg COST_MIN expected INPUT_ACT_LOCAL_SOURCE=0 got=%0d", `QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE !== 0) begin
                $display("FAIL tb_cost_profile_pkg COST_MIN expected CONV1_WEIGHT_LOCAL_SOURCE=0 got=%0d", `QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_FMAX_MHZ !== 60) begin
                $display("FAIL tb_cost_profile_pkg COST_MIN expected FMAX=60 got=%0d", `QHAR_DEFAULT_FMAX_MHZ);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_CONV1_ACC_WIDTH !== 25 || `QHAR_DEFAULT_CONV2_ACC_WIDTH !== 22 ||
                `QHAR_DEFAULT_FC_ACC_WIDTH !== 22 || `QHAR_DEFAULT_GAP_ACC_WIDTH !== 18) begin
                $display("FAIL tb_cost_profile_pkg COST_MIN accumulator widths got conv1=%0d conv2=%0d fc=%0d gap=%0d",
                         `QHAR_DEFAULT_CONV1_ACC_WIDTH, `QHAR_DEFAULT_CONV2_ACC_WIDTH,
                         `QHAR_DEFAULT_FC_ACC_WIDTH, `QHAR_DEFAULT_GAP_ACC_WIDTH);
                fail = fail + 1;
            end
            if (`QHAR_LATENCY_BUDGET_NS !== 100000000) begin
                $display("FAIL tb_cost_profile_pkg COST_MIN expected LATENCY=100000000 got=%0d", `QHAR_LATENCY_BUDGET_NS);
                fail = fail + 1;
            end
        `elsif QHAR_PROFILE_COST
            if (`QHAR_PROFILE_ID !== 1) begin
                $display("FAIL tb_cost_profile_pkg COST expected ID=1 got=%0d", `QHAR_PROFILE_ID);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_PAR_MAC !== 2) begin
                $display("FAIL tb_cost_profile_pkg COST expected PAR_MAC=2 got=%0d", `QHAR_DEFAULT_PAR_MAC);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_CONV1_WEIGHT_CACHE !== 1) begin
                $display("FAIL tb_cost_profile_pkg COST expected CONV1_WEIGHT_CACHE=1 got=%0d", `QHAR_DEFAULT_CONV1_WEIGHT_CACHE);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE !== 0) begin
                $display("FAIL tb_cost_profile_pkg COST expected INPUT_ACT_LOCAL_SOURCE=0 got=%0d", `QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE !== 0) begin
                $display("FAIL tb_cost_profile_pkg COST expected CONV1_WEIGHT_LOCAL_SOURCE=0 got=%0d", `QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_FMAX_MHZ !== 80) begin
                $display("FAIL tb_cost_profile_pkg COST expected FMAX=80 got=%0d", `QHAR_DEFAULT_FMAX_MHZ);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_CONV1_ACC_WIDTH !== 25 || `QHAR_DEFAULT_CONV2_ACC_WIDTH !== 22 ||
                `QHAR_DEFAULT_FC_ACC_WIDTH !== 22 || `QHAR_DEFAULT_GAP_ACC_WIDTH !== 18) begin
                $display("FAIL tb_cost_profile_pkg COST accumulator widths got conv1=%0d conv2=%0d fc=%0d gap=%0d",
                         `QHAR_DEFAULT_CONV1_ACC_WIDTH, `QHAR_DEFAULT_CONV2_ACC_WIDTH,
                         `QHAR_DEFAULT_FC_ACC_WIDTH, `QHAR_DEFAULT_GAP_ACC_WIDTH);
                fail = fail + 1;
            end
            if (`QHAR_LATENCY_BUDGET_NS !== 40000000) begin
                $display("FAIL tb_cost_profile_pkg COST expected LATENCY=40000000 got=%0d", `QHAR_LATENCY_BUDGET_NS);
                fail = fail + 1;
            end
        `else
            // PERF fallback (also reached when QHAR_PROFILE_PERF is set explicitly).
            if (`QHAR_PROFILE_ID !== 0) begin
                $display("FAIL tb_cost_profile_pkg PERF expected ID=0 got=%0d", `QHAR_PROFILE_ID);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_PAR_MAC !== 4) begin
                $display("FAIL tb_cost_profile_pkg PERF expected PAR_MAC=4 got=%0d", `QHAR_DEFAULT_PAR_MAC);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_CONV1_WEIGHT_CACHE !== 0) begin
                $display("FAIL tb_cost_profile_pkg PERF expected CONV1_WEIGHT_CACHE=0 got=%0d", `QHAR_DEFAULT_CONV1_WEIGHT_CACHE);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE !== 1) begin
                $display("FAIL tb_cost_profile_pkg PERF expected INPUT_ACT_LOCAL_SOURCE=1 got=%0d", `QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE !== 1) begin
                $display("FAIL tb_cost_profile_pkg PERF expected CONV1_WEIGHT_LOCAL_SOURCE=1 got=%0d", `QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_FMAX_MHZ !== 100) begin
                $display("FAIL tb_cost_profile_pkg PERF expected FMAX=100 got=%0d", `QHAR_DEFAULT_FMAX_MHZ);
                fail = fail + 1;
            end
            if (`QHAR_DEFAULT_CONV1_ACC_WIDTH !== 32 || `QHAR_DEFAULT_CONV2_ACC_WIDTH !== 32 ||
                `QHAR_DEFAULT_FC_ACC_WIDTH !== 32 || `QHAR_DEFAULT_GAP_ACC_WIDTH !== 32) begin
                $display("FAIL tb_cost_profile_pkg PERF accumulator widths got conv1=%0d conv2=%0d fc=%0d gap=%0d",
                         `QHAR_DEFAULT_CONV1_ACC_WIDTH, `QHAR_DEFAULT_CONV2_ACC_WIDTH,
                         `QHAR_DEFAULT_FC_ACC_WIDTH, `QHAR_DEFAULT_GAP_ACC_WIDTH);
                fail = fail + 1;
            end
            if (`QHAR_LATENCY_BUDGET_NS !== 10000000) begin
                $display("FAIL tb_cost_profile_pkg PERF expected LATENCY=10000000 got=%0d", `QHAR_LATENCY_BUDGET_NS);
                fail = fail + 1;
            end
        `endif

        if (fail == 0) begin
            $display("PASS tb_cost_profile_pkg");
        end else begin
            $display("FAIL tb_cost_profile_pkg total_failures=%0d", fail);
        end
        $finish;
    end
endmodule

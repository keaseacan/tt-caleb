`timescale 1ns/1ps
`default_nettype none
// Independent register-level device/charger model. No PD analog simulation.
module husb238a_model #(
    parameter integer CLK_HZ=1000000,
    parameter integer ATTACH_MS=2,
    parameter integer EPR_SUPPORTED=0,
    parameter integer PPS_SUPPORTED=0
)(
    input wire clk,physical_attach,acknowledge,reject_next,stall,
    input wire device_fault,thermal_fault,bad_adc,
    input wire [4:0] source_caps,
    inout wire scl,sda,
    output reg [7:0] actual_volts,
    output reg [15:0] actual_mv,
    output reg [15:0] request_count,
    output reg device_attached
);
    localparam IDLE=0,ADDRESS=1,REGISTER=2,WRITE=3,READ=4,SLAVE_ACK=5,
        MASTER_ACK=6,WAIT_STOP=7;
    integer phase=IDLE,after_ack=IDLE,bit_count=0,ack_phase=0;
    reg slave_low=0,ack_ok=0,read_load=0;
    reg [7:0] shift=0,tx_byte=0,pointer=0;
    reg [7:0] registers[0:255];
    reg [6:0] five_current=30,nine_current=30;
    reg [7:0] contract_current=125;
    reg [7:0] avs_contract_current=20;
    reg epr_capable=EPR_SUPPORTED,allow_entry=1,epr_mode=0,epr_caps_ready=0;
    reg [7:0] epr_avs_caps=8'ha2,epr_avs_pdp=140;
    reg [7:0] pps_caps0=PPS_SUPPORTED ? 8'h9e : 0;
    reg [7:0] pps_caps1=PPS_SUPPORTED ? 8'h9e : 0;
    reg [7:0] pps_caps2=PPS_SUPPORTED ? 8'h9e : 0;
    reg [7:0] pps_ranges=8'h79;
    integer pps_min_mv=3300,pps_max0_mv=11000,pps_max1_mv=21000,pps_max2_mv=16000;
    integer target_mv=0;
    integer entry_count=0,exit_count=0,cap_count=0;
    integer command_kind=0;
    reg [7:0] target_voltage=0;
    reg signed [8:0] adc_offset=0;
    reg [3:0] contract_code=0,target_code=0;
    reg [7:0] adc=0;
    reg completion_rejected=0;
    reg report_go_failure=1; // Suppress failure IRQ to test missing-completion timeout.
    reg fixed_completion=1;
    integer attach_age=0,ams_age=0,voltage_age=0,i;
    wire enabled=registers[2][3];
    assign sda=slave_low ? 1'b0 : 1'bz;
    function [7:0] volts;
        input [3:0] code;
        begin case(code)
            1: volts=5; 2: volts=9; 3: volts=12; 4: volts=15; 5: volts=20;
            default: volts=0;
        endcase end
    endfunction
    task write_register;
        input [7:0] address,value;
        reg [4:0] selected;
        integer requested_mv,source_max_v;
        begin
`ifdef HUSB_TRACE
            $display("model write %h=%h at %0t",address,value,$time);
`endif
            case(address)
                8'h09: registers[address]=registers[address] & ~value;
                8'h02,8'h0d,8'h0e,8'h0f,8'h19,8'h1a,8'h1b,8'h1e,8'h20,8'h21,8'h22: registers[address]=value;
                8'h18: begin
                    if(!enabled || !device_attached || ams_age!=0 || stall)
                        $fatal(1,"model: invalid or busy HUSB238A command");
                    if(registers[8'h0d]!=0 || registers[8'h0e]!=8'h24 ||
                       registers[8'h0f]!=8'h4f || registers[8'h21]!=21 || registers[8'h22]!=24)
                        $fatal(1,"model: missing HUSB238A candidate initialization");
                    ams_age=CLK_HZ/125; // 8 ms until contract register changes.
                    completion_rejected=reject_next;
                    case(value)
                        8'h01: begin
                            command_kind=0;
                            selected=registers[8'h19][7:3];
                            if(selected==30) begin
                                requested_mv={registers[8'h20][7],registers[8'h1e]}*100;
                                source_max_v=20+epr_avs_caps[6:2];
                                if(!epr_mode || !epr_caps_ready || !epr_avs_caps[7] ||
                                   requested_mv<15000 || requested_mv>24000 ||
                                   requested_mv>source_max_v*1000 || requested_mv%100!=0 ||
                                   registers[8'h20][6:0]!=20 || registers[8'h19][2:0]!=0 ||
                                   requested_mv>epr_avs_pdp*1000)
                                    $fatal(1,"model: invalid EPR AVS request");
                                target_code=13; target_voltage=requested_mv/1000; target_mv=requested_mv;
                            end else if(selected>=6 && selected<=8) begin
                                requested_mv=3000+20*{registers[8'h19][1:0],registers[8'h1a]};
                                if(epr_mode || !registers[8'h0f][6] || registers[8'h19][2] || registers[8'h1b]!=20)
                                    $fatal(1,"model: malformed PPS selection");
                                target_code=selected; target_mv=requested_mv; target_voltage=requested_mv/1000;
                                if(requested_mv<pps_min_mv ||
                                  (selected==6 && (!pps_caps0[7] || pps_caps0[6:0]<10 || requested_mv>pps_max0_mv)) ||
                                  (selected==7 && (!pps_caps1[7] || pps_caps1[6:0]<10 || requested_mv>pps_max1_mv)) ||
                                  (selected==8 && (!pps_caps2[7] || pps_caps2[6:0]<10 || requested_mv>pps_max2_mv)))
                                    completion_rejected=1;
                            end else begin
                                // A fixed SPR PDO may be requested while EPR
                                // mode remains active (using EPR_Request).
                                if(selected<1 || selected>5 || !source_caps[selected-1] ||
                                   registers[8'h19][2:0]!=0 || (selected==1 && five_current<10) || (selected==2 && nine_current<10))
                                    $fatal(1,"model: unsupported HUSB238A fixed selection");
                                target_code={1'b0,selected[2:0]}; target_voltage=volts(target_code); target_mv=target_voltage*1000;
                            end
                            request_count=request_count+1;
                        end
                        8'h19: begin
                            if(epr_mode || !epr_capable || contract_code<1 || contract_code>5 || actual_volts>20 || voltage_age!=0)
                                $fatal(1,"model: EPR entry without a suitable SPR contract");
                            command_kind=1; entry_count=entry_count+1;
                            if(!allow_entry) completion_rejected=1;
                        end
                        8'h18: begin
                            if(!epr_mode) $fatal(1,"model: EPR capabilities before entry");
                            command_kind=2; cap_count=cap_count+1;
                        end
                        8'h1a: begin
                            if(!epr_mode) $fatal(1,"model: exit without EPR mode");
                            if(contract_code<1 || contract_code>5 || actual_volts>20 || voltage_age!=0)
                                $fatal(1,"model: EPR exit before a settled SPR fixed-PDO contract");
                            command_kind=3; exit_count=exit_count+1;
                        end
                        default: $fatal(1,"model: unexpected GO command %h",value);
                    endcase
                end
                default: $fatal(1,"model: unexpected register write %h",address);
            endcase
        end
    endtask
    function [7:0] read_register;
        input [7:0] address;
        begin case(address)
            8'h09: read_register=registers[9];
            8'h72: read_register=device_attached ? pps_caps0 : 0;
            8'h73: read_register=device_attached ? pps_caps1 : 0;
            8'h74: read_register=device_attached ? pps_caps2 : 0;
            8'h75: read_register=pps_ranges;
            8'h63: read_register={(ams_age!=0 || stall),epr_mode,2'b00,thermal_fault,2'b00,device_attached};
            8'h64: read_register={3'b000,device_attached,1'b0,1'b1,device_fault,1'b0};
            8'h65: read_register=8'h10;
            8'h66: read_register=0;
            8'h69: read_register={7'b0,(epr_capable && device_attached)};
            8'h67: read_register={contract_code,4'b0000};
            8'h68: read_register=(contract_code==13 || (contract_code>=6 && contract_code<=8)) ? avs_contract_current : contract_current;
            8'h6a: read_register={source_caps[0] && device_attached,five_current};
            8'h6b: read_register={source_caps[1] && device_attached,nine_current};
            8'h6c: read_register={source_caps[2] && device_attached,7'd30};
            8'h6d: read_register={source_caps[3] && device_attached,7'd30};
            8'h6e: read_register={source_caps[4] && device_attached,7'd30};
            8'h78: read_register=epr_mode && epr_caps_ready ? epr_avs_pdp : 0;
            8'h79: read_register=epr_mode && epr_caps_ready ? epr_avs_caps : 0;
            8'h87: read_register=bad_adc ? 8'd200 : adc+adc_offset;
            default: read_register=registers[address];
        endcase end
    endfunction
    initial begin
        for(i=0;i<256;i=i+1) registers[i]=0;
        registers[2]=3;
        actual_volts=0; request_count=0; device_attached=0;
    end
    always @(posedge clk) begin
        if(!physical_attach || !enabled) begin
            device_attached=0; attach_age=CLK_HZ*ATTACH_MS/1000;
            contract_code=0; adc=0; actual_volts=0; actual_mv=0; ams_age=0; voltage_age=0;
            epr_mode=0; epr_caps_ready=0;
        end else if(!device_attached) begin
            if(attach_age!=0) attach_age=attach_age-1;
            else begin
                device_attached=1;
                // Deliberately boot at an autonomous high contract. The host
                // must explicitly select/verify 5 V before enabling its load.
                contract_code=source_caps[4] ? 5 : 1;
                actual_volts=volts(contract_code); actual_mv=actual_volts*1000; adc=actual_volts*8;
            end
        end else begin
            if(ams_age!=0 && !stall) begin
                ams_age=ams_age-1;
                if(ams_age==0 && completion_rejected && report_go_failure) registers[9]=registers[9] | 8'h04;
                if(ams_age==0 && !completion_rejected) begin
                    case(command_kind)
                        0: begin
                            contract_code=target_code;
                            if(fixed_completion || target_code==13 || (target_code>=6 && target_code<=8)) registers[9]=registers[9] | 8'h01;
                            voltage_age=CLK_HZ/250; // ADC/power path settles 4 ms later.
                        end
                        1: epr_mode=1;
                        2: epr_caps_ready=1;
                        3: begin epr_mode=0; epr_caps_ready=0; end
                    endcase
                end
            end
            if(voltage_age!=0) begin
                voltage_age=voltage_age-1;
                if(voltage_age==0) begin actual_volts=target_voltage; actual_mv=target_mv; adc=target_mv/125; end
            end
        end
    end
    always @(negedge sda) if(scl===1'b1) begin
        phase=ADDRESS; bit_count=0; shift=0; slave_low=0;
    end
    always @(posedge sda) if(scl===1'b1) begin phase=IDLE; slave_low=0; end
    always @(posedge scl) begin
        if(phase==ADDRESS || phase==REGISTER || phase==WRITE) begin
            shift={shift[6:0],sda};
            if(bit_count==7) begin
                bit_count=0; ack_ok=1; ack_phase=0;
                if(phase==ADDRESS) begin
`ifdef HUSB_TRACE
                    $display("model address byte %h at %0t",shift,$time);
`endif
                    ack_ok=acknowledge && shift[7:1]==7'h42;
                    after_ack=!ack_ok ? WAIT_STOP : (shift[0] ? READ : REGISTER);
                end else if(phase==REGISTER) begin pointer=shift; after_ack=WRITE; end
                else begin write_register(pointer,shift); pointer=pointer+1'b1; after_ack=WRITE; end
                phase=SLAVE_ACK;
            end else bit_count=bit_count+1;
        end else if(phase==SLAVE_ACK) ack_phase=1;
        else if(phase==READ) begin
            if(bit_count==7) begin phase=MASTER_ACK; bit_count=0; end
            else bit_count=bit_count+1;
        end else if(phase==MASTER_ACK) begin
            if(sda===1'b0) $fatal(1,"model: host must use single-register reads");
            else phase=WAIT_STOP;
        end
    end
    always @(negedge scl) begin
        if(phase==SLAVE_ACK) begin
            if(ack_phase==0) slave_low=ack_ok;
            else begin
                slave_low=0; phase=after_ack;
                if(phase==READ) begin
                    tx_byte=read_register(pointer); pointer=pointer+1'b1;
                    slave_low=!tx_byte[7]; read_load=0; bit_count=0;
                end
            end
        end else if(phase==READ) begin
            if(read_load) begin
                tx_byte=read_register(pointer); pointer=pointer+1'b1;
                read_load=0; bit_count=0;
            end
            slave_low=!tx_byte[7-bit_count];
        end else slave_low=0;
    end
endmodule

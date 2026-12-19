using System;
using System.Collections.Generic;
using Antmicro.Renode.Core;
using Antmicro.Renode.Core.Structure;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Peripherals.Bus;
using Antmicro.Renode.Peripherals.Sensor;
using Antmicro.Renode.Time;
using Antmicro.Renode.Utilities.RESD;

namespace Antmicro.Renode.Peripherals.Analog
{
    // ADC1 of STM32F103 (RM0008 chapter 11). Regular group, software trigger, single and scan sequences.
    // Not modelled (writes are stored, behaviour is ignored): injected group, DMA, analog watchdog,
    // continuous mode, dual mode, external triggers, temperature sensor and Vrefint inputs.
    public class STM32F1_ADC : IDoubleWordPeripheral, IKnownSize, IADC
    {
        public STM32F1_ADC(IMachine machine, double referenceVoltage = 3.3)
        {
            this.machine = machine;
            this.referenceVoltage = (decimal)referenceVoltage;
            IRQ = new GPIO();
            container = new SimpleContainerHelper<IRESDSampleSource<VoltageSample>>(machine, this);
            channels = new ADCChannelSource[ChannelCount];
            for(var channel = 0; channel < ChannelCount; channel++)
            {
                channels[channel] = new ADCChannelSource(0u);
            }
            Reset();
        }

        public void Reset()
        {
            Array.Clear(registers, 0, registers.Length);
            dataRegister = 0;
            IRQ.Unset();
            foreach(var channel in channels)
            {
                channel.Reset();
            }
        }

        public uint ReadDoubleWord(long offset)
        {
            if(offset < 0 || offset >= RegisterBlockSize)
            {
                this.Log(LogLevel.Warning, "Read outside the register block at 0x{0:X}", offset);
                return 0;
            }
            switch((Register)offset)
            {
            case Register.DR:
                registers[RegisterIndex(Register.SR)] &= ~StatusEndOfConversion;
                UpdateInterrupt();
                return dataRegister;
            default:
                return registers[RegisterIndex((Register)offset)];
            }
        }

        public void WriteDoubleWord(long offset, uint value)
        {
            if(offset < 0 || offset >= RegisterBlockSize)
            {
                this.Log(LogLevel.Warning, "Write outside the register block at 0x{0:X}", offset);
                return;
            }
            var register = (Register)offset;
            switch(register)
            {
            case Register.SR:
                registers[RegisterIndex(register)] &= value | ~StatusWritableMask;
                UpdateInterrupt();
                break;
            case Register.CR1:
                registers[RegisterIndex(register)] = value;
                UpdateInterrupt();
                break;
            case Register.CR2:
                WriteControl2(value);
                break;
            case Register.DR:
                this.Log(LogLevel.Warning, "Write to read-only DR ignored");
                break;
            default:
                registers[RegisterIndex(register)] = value;
                break;
            }
        }

        public string GetDefaultChannelName(int channel) => $"in{channel}";

        public long Size => 0x400;

        public GPIO IRQ { get; }

        public int ADCChannelCount => ChannelCount;

        // Channels can only be registered once the machine knows this peripheral, which is after the constructor.
        public SimpleContainerHelper<IRESDSampleSource<VoltageSample>> ADCContainer
        {
            get
            {
                if(!channelsRegistered)
                {
                    channelsRegistered = true;
                    for(var channel = 0; channel < ChannelCount; channel++)
                    {
                        container.Register(channels[channel], new NumberRegistrationPoint<int>(channel));
                    }
                }
                return container;
            }
        }

        private void WriteControl2(uint value)
        {
            var previous = registers[RegisterIndex(Register.CR2)];
            var calibrationRequested = (value & Control2Calibrate) != 0 && (previous & Control2Calibrate) == 0;
            var resetCalibrationRequested = (value & Control2ResetCalibration) != 0 && (previous & Control2ResetCalibration) == 0;
            var startRequested = (value & Control2Start) != 0;

            // CAL, RSTCAL and SWSTART are cleared by hardware, so they are not kept in the register.
            registers[RegisterIndex(Register.CR2)] = (value & ~Control2Start) | (previous & (Control2Calibrate | Control2ResetCalibration));

            if((value & Control2Dma) != 0 || (value & Control2Continuous) != 0)
            {
                this.Log(LogLevel.Warning, "DMA and continuous mode are not modelled (TBD)");
            }
            if(calibrationRequested || resetCalibrationRequested)
            {
                var bit = calibrationRequested ? Control2Calibrate : Control2ResetCalibration;
                if((value & Control2AdcOn) == 0)
                {
                    registers[RegisterIndex(Register.CR2)] &= ~bit;
                    this.Log(LogLevel.Warning, "Calibration requested while ADON is clear, ignored");
                }
                else
                {
                    machine.ScheduleAction(TimeInterval.FromMicroseconds(CalibrationTimeMicroseconds), _ => registers[RegisterIndex(Register.CR2)] &= ~bit, "adc calibration");
                }
            }
            if(startRequested)
            {
                StartRegularConversion();
            }
        }

        private void StartRegularConversion()
        {
            var control2 = registers[RegisterIndex(Register.CR2)];
            if((control2 & Control2AdcOn) == 0)
            {
                this.Log(LogLevel.Warning, "SWSTART while ADON is clear, ignored");
                return;
            }
            var softwareTrigger = (control2 & Control2ExternalTrigger) != 0 && ((control2 >> Control2ExternalSelectPosition) & 7u) == SoftwareStartSelect;
            if(!softwareTrigger)
            {
                this.Log(LogLevel.Warning, "SWSTART needs EXTTRIG=1 and EXTSEL=111, ignored");
                return;
            }

            registers[RegisterIndex(Register.SR)] |= StatusStart;
            var scan = (registers[RegisterIndex(Register.CR1)] & Control1Scan) != 0;
            var length = scan ? (int)((registers[RegisterIndex(Register.SQR1)] >> SequenceLengthPosition) & 0xF) + 1 : 1;
            var raw = 0u;
            for(var rank = 0; rank < length; rank++)
            {
                raw = Convert(SequenceChannel(rank));
            }
            dataRegister = (control2 & Control2AlignLeft) != 0 ? raw << 4 : raw;
            registers[RegisterIndex(Register.SR)] |= StatusEndOfConversion;
            registers[RegisterIndex(Register.SR)] &= ~StatusStart;
            UpdateInterrupt();
        }

        private int SequenceChannel(int rank)
        {
            var register = rank < 6 ? Register.SQR3 : rank < 12 ? Register.SQR2 : Register.SQR1;
            var slot = rank % 6;
            return (int)((registers[RegisterIndex(register)] >> (5 * slot)) & 0x1F);
        }

        private uint Convert(int channel)
        {
            if(channel >= ChannelCount)
            {
                this.Log(LogLevel.Warning, "Conversion of nonexistent channel {0}", channel);
                return 0;
            }
            var raw = Math.Round(channels[channel].Volts / referenceVoltage * MaxRaw, MidpointRounding.AwayFromZero);
            return (uint)Math.Max(0m, Math.Min(MaxRaw, raw));
        }

        private void UpdateInterrupt()
        {
            var enabled = (registers[RegisterIndex(Register.CR1)] & Control1EndOfConversionInterrupt) != 0;
            var pending = (registers[RegisterIndex(Register.SR)] & StatusEndOfConversion) != 0;
            IRQ.Set(enabled && pending);
        }

        private static int RegisterIndex(Register register) => (int)register / 4;

        private const int ChannelCount = 18;
        private const int RegisterBlockSize = 0x50;
        private const decimal MaxRaw = 4095m;
        private const uint CalibrationTimeMicroseconds = 10;
        private const uint StatusEndOfConversion = 1u << 1;
        private const uint StatusStart = 1u << 4;
        private const uint StatusWritableMask = 0x1F;
        private const uint Control1Scan = 1u << 8;
        private const uint Control1EndOfConversionInterrupt = 1u << 5;
        private const uint Control2AdcOn = 1u << 0;
        private const uint Control2Continuous = 1u << 1;
        private const uint Control2Calibrate = 1u << 2;
        private const uint Control2ResetCalibration = 1u << 3;
        private const uint Control2Dma = 1u << 8;
        private const uint Control2AlignLeft = 1u << 11;
        private const int Control2ExternalSelectPosition = 17;
        private const uint Control2ExternalTrigger = 1u << 20;
        private const uint Control2Start = 1u << 22;
        private const uint SoftwareStartSelect = 7u;
        private const int SequenceLengthPosition = 20;

        private readonly IMachine machine;
        private readonly decimal referenceVoltage;
        private readonly SimpleContainerHelper<IRESDSampleSource<VoltageSample>> container;
        private readonly ADCChannelSource[] channels;
        private bool channelsRegistered;
        private readonly uint[] registers = new uint[RegisterBlockSize / 4];
        private uint dataRegister;

        private enum Register : long
        {
            SR = 0x00,
            CR1 = 0x04,
            CR2 = 0x08,
            SMPR1 = 0x0C,
            SMPR2 = 0x10,
            SQR1 = 0x2C,
            SQR2 = 0x30,
            SQR3 = 0x34,
            DR = 0x4C,
        }
    }
}

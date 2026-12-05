*** Variables ***
${ROOT}                     ${CURDIR}/..

*** Keywords ***
Create Rover
    Execute Command         $companion_elf=@${ROOT}/prebuilt/companion.elf
    Execute Command         $autopilot_elf=@${ROOT}/prebuilt/autopilot_stub.elf
    Execute Command         include @${ROOT}/renode/panteleimon.resc
    ${c}=                   Create Terminal Tester    sysbus.usart3    machine=companion    defaultPauseEmulation=true
    ${a}=                   Create Terminal Tester    sysbus.usart3    machine=autopilot    defaultPauseEmulation=true
    Set Suite Variable      ${COMPANION}    ${c}
    Set Suite Variable      ${AUTOPILOT}    ${a}
    Start Emulation

Companion Says
    [Arguments]             ${text}    ${timeout}=5
    Wait For Line On Uart   ${text}    timeout=${timeout}    testerId=${COMPANION}

Autopilot Says
    [Arguments]             ${text}    ${timeout}=5
    Wait For Line On Uart   ${text}    timeout=${timeout}    testerId=${AUTOPILOT}

Press On Companion
    [Arguments]             ${key}
    Write Char On Uart      ${key}    testerId=${COMPANION}

*** Test Cases ***
Should Drive And Stop For An Obstacle
    Create Rover
    Companion Says          state: DRIVING
    Autopilot Says          motors: moving
    Press On Companion      o
    Companion Says          state: STOPPED for obstacle
    Autopilot Says          motors: stopped by command

Should Fall Back To Hold When Vision Hangs
    Create Rover
    Autopilot Says          motors: moving
    Press On Companion      h
    Companion Says          VISION STALE
    Autopilot Says          GCS Failsafe: mode HOLD    timeout=6
    Press On Companion      h
    Companion Says          WAITING for armed GUIDED autopilot
    # Recovery alone must not restart the rover; an operator has to.
    Run Keyword And Expect Error    *    Autopilot Says    motors: moving    timeout=3
    Write Char On Uart      g    testerId=${AUTOPILOT}
    Autopilot Says          operator: mode GUIDED
    Autopilot Says          motors: moving

Should Unlock Only When Not Driving
    Create Rover
    Companion Says          state: DRIVING
    Press On Companion      u
    Companion Says          lock: refused while driving
    Press On Companion      o
    Companion Says          state: STOPPED for obstacle
    Execute Command         mach set "companion"
    ${lock}=                Create LED Tester    sysbus.gpioPortB.lock    machine=companion
    Press On Companion      u
    Assert LED State        true     timeout=1    testerId=${lock}
    Assert LED State        false    timeout=5    testerId=${lock}

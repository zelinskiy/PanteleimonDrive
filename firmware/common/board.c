#include "board.h"
#include "FreeRTOS.h"
#include "semphr.h"
#include "stream_buffer.h"
#include "task.h"

#define REG(a) (*(volatile uint32_t *)(a))

#define RCC_AHB4ENR  REG(0x580244E0u)
#define RCC_APB1LENR REG(0x580244E8u)
#define GPIOB_MODER  REG(0x58020400u)
#define GPIOB_BSRR   REG(0x58020418u)
#define NVIC_ISER1   REG(0xE000E104u)
#define NVIC_IPR(n)  (*(volatile uint8_t *)(0xE000E400u + (n)))

typedef struct {
    volatile uint32_t CR1, CR2, CR3, BRR, GTPR, RTOR, RQR, ISR, ICR, RDR, TDR;
} Usart;

#define USART2 ((Usart *)0x40004400u)
#define USART3 ((Usart *)0x40004800u)
#define USART_CLOCK_HZ 125000000u

static StreamBufferHandle_t link_rx, console_rx;
static SemaphoreHandle_t console_lock;

static void usart_init(Usart *u, uint32_t baud, uint32_t cr3, int irq)
{
    u->BRR = (USART_CLOCK_HZ + baud / 2) / baud;
    u->CR3 = cr3;
    u->CR1 = (1u << 0) | (1u << 2) | (1u << 3) | (1u << 5); /* UE RE TE RXNEIE */
    NVIC_IPR(irq) = 0x60;
    NVIC_ISER1 = 1u << (irq - 32);
}

static void usart_write(Usart *u, const uint8_t *data, size_t len)
{
    while (len--) {
        while (!(u->ISR & (1u << 7))) {} /* TXE */
        u->TDR = *data++;
    }
}

static void usart_isr(Usart *u, StreamBufferHandle_t rx)
{
    BaseType_t woken = pdFALSE;
    while (u->ISR & (1u << 5)) { /* RXNE */
        uint8_t byte = (uint8_t)u->RDR;
        xStreamBufferSendFromISR(rx, &byte, 1, &woken);
    }
    u->ICR = 1u << 3; /* clear overrun */
    portYIELD_FROM_ISR(woken);
}

void USART2_IRQHandler(void) { usart_isr(USART2, link_rx); }
void USART3_IRQHandler(void) { usart_isr(USART3, console_rx); }

void board_init(void)
{
    RCC_AHB4ENR |= 1u << 1;                    /* GPIOB */
    RCC_APB1LENR |= (1u << 17) | (1u << 18);   /* USART2, USART3 */
    GPIOB_MODER = (GPIOB_MODER & ~0xFu) | 0x5u; /* PB0, PB1 outputs */
    pin_write(PIN_LIGHTS, false);
    pin_write(PIN_LOCK, false);
}

void link_init(void)
{
    link_rx = xStreamBufferCreate(2048, 1);
    configASSERT(link_rx);
    /* RTSE | CTSE. Renode does not model flow control; pin muxing is omitted. */
    usart_init(USART2, 921600, (1u << 8) | (1u << 9), 38);
}

void link_write(const uint8_t *data, size_t len) 
{ 
    usart_write(USART2, data, len); 
}

size_t link_read(uint8_t *data, size_t cap)
{
    return xStreamBufferReceive(link_rx, data, cap, 0);
}

void console_init(void)
{
    console_rx = xStreamBufferCreate(64, 1);
    console_lock = xSemaphoreCreateMutex();
    configASSERT(console_rx && console_lock);
    usart_init(USART3, 115200, 0, 39);
}

void console_line(const char *text)
{
    xSemaphoreTake(console_lock, portMAX_DELAY);
    const char *end = text;
    while (*end) end++;
    usart_write(USART3, (const uint8_t *)text, (size_t)(end - text));
    usart_write(USART3, (const uint8_t *)"\r\n", 2);
    xSemaphoreGive(console_lock);
}

int console_getc(void)
{
    uint8_t byte;
    while (xStreamBufferReceive(console_rx, &byte, 1, portMAX_DELAY) != 1) {}
    return byte;
}

void pin_write(int pin, bool on) { GPIOB_BSRR = 1u << (on ? pin : pin + 16); }

uint32_t now_ms(void) { return xTaskGetTickCount() * portTICK_PERIOD_MS; }

/* Sleep when idle, so Renode does not burn host CPU. */
void vApplicationIdleHook(void) { __asm volatile("wfi"); }

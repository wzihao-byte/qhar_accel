#include <errno.h>
#include <inttypes.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdarg.h>
#include <string.h>

#include "esp_event.h"
#include "esp_log.h"
#include "esp_mac.h"
#include "esp_netif.h"
#include "esp_system.h"
#include "esp_timer.h"
#include "esp_wifi.h"
#include "freertos/FreeRTOS.h"
#include "freertos/event_groups.h"
#include "freertos/semphr.h"
#include "freertos/task.h"
#include "lwip/inet.h"
#include "lwip/sockets.h"
#include "nvs_flash.h"
#include "sdkconfig.h"

#define WIFI_CONNECTED_BIT BIT0
#define WIFI_FAIL_BIT BIT1
#define CSI_LINE_BUF_SIZE 4096

static const char *TAG = "qhar_csi_raw";
static EventGroupHandle_t s_wifi_event_group;
static SemaphoreHandle_t s_print_mutex;
static char s_csi_line[CSI_LINE_BUF_SIZE];
static int s_retry_num;
static volatile uint32_t s_csi_count;
static volatile uint32_t s_udp_count;

static void locked_printf(const char *fmt, ...)
{
    if (s_print_mutex != NULL) {
        xSemaphoreTake(s_print_mutex, portMAX_DELAY);
    }

    va_list args;
    va_start(args, fmt);
    vprintf(fmt, args);
    va_end(args);

    if (s_print_mutex != NULL) {
        xSemaphoreGive(s_print_mutex);
    }
}

static void init_nvs(void)
{
    esp_err_t ret = nvs_flash_init();
    if (ret == ESP_ERR_NVS_NO_FREE_PAGES || ret == ESP_ERR_NVS_NEW_VERSION_FOUND) {
        ESP_ERROR_CHECK(nvs_flash_erase());
        ret = nvs_flash_init();
    }
    ESP_ERROR_CHECK(ret);
}

static void print_status_task(void *arg)
{
    const char *role = (const char *)arg;
    while (true) {
        locked_printf(
            "QHAR_CSI_STATUS role=%s ssid=%s channel=%d csi=%" PRIu32 " udp=%" PRIu32 "\n",
            role,
            CONFIG_QHAR_CSI_WIFI_SSID,
            CONFIG_QHAR_CSI_WIFI_CHANNEL,
            s_csi_count,
            s_udp_count);
        vTaskDelay(pdMS_TO_TICKS(2000));
    }
}

static void csi_rx_cb(void *ctx, wifi_csi_info_t *data)
{
    if (data == NULL || data->buf == NULL || data->len == 0) {
        return;
    }

    const wifi_pkt_rx_ctrl_t *rx = &data->rx_ctrl;
    const int64_t now_us = esp_timer_get_time();
    s_csi_count++;

    if (s_print_mutex != NULL && xSemaphoreTake(s_print_mutex, 0) != pdTRUE) {
        return;
    }

    size_t off = 0;
    bool overflow = false;
#define APPEND_CSI(...) do { \
        if (!overflow && off < sizeof(s_csi_line)) { \
            int written = snprintf(&s_csi_line[off], sizeof(s_csi_line) - off, __VA_ARGS__); \
            if (written < 0 || (size_t)written >= sizeof(s_csi_line) - off) { \
                overflow = true; \
            } else { \
                off += (size_t)written; \
            } \
        } \
    } while (0)

    APPEND_CSI(
        "CSI_DATA,RX,%02x:%02x:%02x:%02x:%02x:%02x,"
        "%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,"
        "%" PRIu32 ",%d,%d,%d,1,%" PRId64 ",%u,\"[",
        data->mac[0], data->mac[1], data->mac[2],
        data->mac[3], data->mac[4], data->mac[5],
        (int)rx->rssi, (int)rx->rate, (int)rx->sig_mode,
        (int)rx->mcs, (int)rx->cwb, (int)rx->smoothing,
        (int)rx->not_sounding, (int)rx->aggregation, (int)rx->stbc,
        (int)rx->fec_coding, (int)rx->sgi, (int)rx->noise_floor,
        (int)rx->ampdu_cnt, (int)rx->channel, (int)rx->secondary_channel,
        (uint32_t)rx->timestamp, (int)rx->ant, (int)rx->sig_len,
        (int)rx->rx_state, (int64_t)now_us, (unsigned)data->len);

    for (uint16_t i = 0; i < data->len && !overflow; i++) {
        APPEND_CSI("%s%d", i == 0 ? "" : " ", (int)data->buf[i]);
    }
    APPEND_CSI("]\"\n");
#undef APPEND_CSI

    if (!overflow) {
        fwrite(s_csi_line, 1, off, stdout);
    }
    if (s_print_mutex != NULL) {
        xSemaphoreGive(s_print_mutex);
    }
}

static void udp_server_task(void *arg)
{
    int sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_IP);
    if (sock < 0) {
        ESP_LOGE(TAG, "socket failed errno=%d", errno);
        vTaskDelete(NULL);
        return;
    }

    struct sockaddr_in listen_addr = {
        .sin_family = AF_INET,
        .sin_port = htons(CONFIG_QHAR_CSI_UDP_PORT),
        .sin_addr.s_addr = htonl(INADDR_ANY),
    };
    if (bind(sock, (struct sockaddr *)&listen_addr, sizeof(listen_addr)) < 0) {
        ESP_LOGE(TAG, "bind failed errno=%d", errno);
        close(sock);
        vTaskDelete(NULL);
        return;
    }

    uint8_t rx_buf[128];
    while (true) {
        int len = recv(sock, rx_buf, sizeof(rx_buf), 0);
        if (len > 0) {
            s_udp_count++;
        }
    }
}

static void init_csi(void)
{
    wifi_csi_config_t csi_config = {
        .lltf_en = true,
        .htltf_en = true,
        .stbc_htltf2_en = true,
        .ltf_merge_en = true,
        .channel_filter_en = false,
        .manu_scale = false,
        .shift = 0,
        .dump_ack_en = false,
    };

    ESP_ERROR_CHECK(esp_wifi_set_promiscuous(true));
    ESP_ERROR_CHECK(esp_wifi_set_csi_config(&csi_config));
    ESP_ERROR_CHECK(esp_wifi_set_csi_rx_cb(csi_rx_cb, NULL));
    ESP_ERROR_CHECK(esp_wifi_set_csi(true));
}

static void rx_ap_event_handler(void *arg, esp_event_base_t event_base, int32_t event_id, void *event_data)
{
    if (event_base != WIFI_EVENT) {
        return;
    }
    if (event_id == WIFI_EVENT_AP_STACONNECTED) {
        wifi_event_ap_staconnected_t *event = (wifi_event_ap_staconnected_t *)event_data;
        locked_printf("QHAR_CSI_STATUS station_join mac=%02x:%02x:%02x:%02x:%02x:%02x aid=%d\n",
                      event->mac[0], event->mac[1], event->mac[2],
                      event->mac[3], event->mac[4], event->mac[5], event->aid);
    } else if (event_id == WIFI_EVENT_AP_STADISCONNECTED) {
        wifi_event_ap_stadisconnected_t *event = (wifi_event_ap_stadisconnected_t *)event_data;
        locked_printf("QHAR_CSI_STATUS station_leave aid=%d reason=%d\n", event->aid, event->reason);
    }
}

static void run_rx_ap(void)
{
    ESP_ERROR_CHECK(esp_netif_init());
    ESP_ERROR_CHECK(esp_event_loop_create_default());
    esp_netif_create_default_wifi_ap();

    wifi_init_config_t cfg = WIFI_INIT_CONFIG_DEFAULT();
    ESP_ERROR_CHECK(esp_wifi_init(&cfg));
    ESP_ERROR_CHECK(esp_event_handler_instance_register(
        WIFI_EVENT, ESP_EVENT_ANY_ID, rx_ap_event_handler, NULL, NULL));

    wifi_config_t wifi_config = {0};
    strlcpy((char *)wifi_config.ap.ssid, CONFIG_QHAR_CSI_WIFI_SSID, sizeof(wifi_config.ap.ssid));
    strlcpy((char *)wifi_config.ap.password, CONFIG_QHAR_CSI_WIFI_PASSWORD, sizeof(wifi_config.ap.password));
    wifi_config.ap.ssid_len = strlen(CONFIG_QHAR_CSI_WIFI_SSID);
    wifi_config.ap.channel = CONFIG_QHAR_CSI_WIFI_CHANNEL;
    wifi_config.ap.max_connection = 4;
    wifi_config.ap.authmode = strlen(CONFIG_QHAR_CSI_WIFI_PASSWORD) == 0 ? WIFI_AUTH_OPEN : WIFI_AUTH_WPA2_PSK;
    wifi_config.ap.pmf_cfg.required = false;

    ESP_ERROR_CHECK(esp_wifi_set_ps(WIFI_PS_NONE));
    ESP_ERROR_CHECK(esp_wifi_set_mode(WIFI_MODE_AP));
    ESP_ERROR_CHECK(esp_wifi_set_config(WIFI_IF_AP, &wifi_config));
    ESP_ERROR_CHECK(esp_wifi_start());
    init_csi();

    xTaskCreate(udp_server_task, "udp_server", 4096, NULL, 5, NULL);
    xTaskCreate(print_status_task, "status", 3072, "rx_ap", 4, NULL);
    locked_printf("QHAR_CSI_STATUS role=rx_ap ready ssid=%s channel=%d port=%d\n",
                  CONFIG_QHAR_CSI_WIFI_SSID, CONFIG_QHAR_CSI_WIFI_CHANNEL, CONFIG_QHAR_CSI_UDP_PORT);
}

static void tx_event_handler(void *arg, esp_event_base_t event_base, int32_t event_id, void *event_data)
{
    if (event_base == WIFI_EVENT && event_id == WIFI_EVENT_STA_START) {
        esp_wifi_connect();
    } else if (event_base == WIFI_EVENT && event_id == WIFI_EVENT_STA_DISCONNECTED) {
        if (s_retry_num < 100) {
            esp_wifi_connect();
            s_retry_num++;
        } else {
            xEventGroupSetBits(s_wifi_event_group, WIFI_FAIL_BIT);
        }
    } else if (event_base == IP_EVENT && event_id == IP_EVENT_STA_GOT_IP) {
        s_retry_num = 0;
        xEventGroupSetBits(s_wifi_event_group, WIFI_CONNECTED_BIT);
    }
}

static void tx_udp_task(void *arg)
{
    struct sockaddr_in dest_addr = {
        .sin_family = AF_INET,
        .sin_port = htons(CONFIG_QHAR_CSI_UDP_PORT),
        .sin_addr.s_addr = inet_addr("192.168.4.1"),
    };

    int sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_IP);
    if (sock < 0) {
        ESP_LOGE(TAG, "socket failed errno=%d", errno);
        vTaskDelete(NULL);
        return;
    }

    uint32_t seq = 0;
    char payload[64];
    while (true) {
        int len = snprintf(payload, sizeof(payload), "qhar-csi-tx:%" PRIu32, seq++);
        int sent = sendto(sock, payload, len, 0, (struct sockaddr *)&dest_addr, sizeof(dest_addr));
        if (sent > 0) {
            s_udp_count++;
        }
        vTaskDelay(pdMS_TO_TICKS(CONFIG_QHAR_CSI_TX_INTERVAL_MS));
    }
}

static void run_tx_sta(void)
{
    s_wifi_event_group = xEventGroupCreate();
    ESP_ERROR_CHECK(esp_netif_init());
    ESP_ERROR_CHECK(esp_event_loop_create_default());
    esp_netif_create_default_wifi_sta();

    wifi_init_config_t cfg = WIFI_INIT_CONFIG_DEFAULT();
    ESP_ERROR_CHECK(esp_wifi_init(&cfg));
    ESP_ERROR_CHECK(esp_event_handler_instance_register(WIFI_EVENT, ESP_EVENT_ANY_ID, tx_event_handler, NULL, NULL));
    ESP_ERROR_CHECK(esp_event_handler_instance_register(IP_EVENT, IP_EVENT_STA_GOT_IP, tx_event_handler, NULL, NULL));

    wifi_config_t wifi_config = {0};
    strlcpy((char *)wifi_config.sta.ssid, CONFIG_QHAR_CSI_WIFI_SSID, sizeof(wifi_config.sta.ssid));
    strlcpy((char *)wifi_config.sta.password, CONFIG_QHAR_CSI_WIFI_PASSWORD, sizeof(wifi_config.sta.password));
    wifi_config.sta.threshold.authmode = WIFI_AUTH_OPEN;

    ESP_ERROR_CHECK(esp_wifi_set_ps(WIFI_PS_NONE));
    ESP_ERROR_CHECK(esp_wifi_set_mode(WIFI_MODE_STA));
    ESP_ERROR_CHECK(esp_wifi_set_config(WIFI_IF_STA, &wifi_config));
    ESP_ERROR_CHECK(esp_wifi_start());

    EventBits_t bits = xEventGroupWaitBits(
        s_wifi_event_group, WIFI_CONNECTED_BIT | WIFI_FAIL_BIT, pdFALSE, pdFALSE, portMAX_DELAY);
    if (bits & WIFI_CONNECTED_BIT) {
        locked_printf("QHAR_CSI_STATUS role=tx_sta connected ssid=%s interval_ms=%d port=%d\n",
                      CONFIG_QHAR_CSI_WIFI_SSID, CONFIG_QHAR_CSI_TX_INTERVAL_MS, CONFIG_QHAR_CSI_UDP_PORT);
        xTaskCreate(tx_udp_task, "tx_udp", 4096, NULL, 5, NULL);
        xTaskCreate(print_status_task, "status", 3072, "tx_sta", 4, NULL);
    } else {
        locked_printf("QHAR_CSI_STATUS role=tx_sta connect_failed ssid=%s\n", CONFIG_QHAR_CSI_WIFI_SSID);
    }
}

void app_main(void)
{
    esp_log_level_set("*", ESP_LOG_WARN);
    init_nvs();
    s_print_mutex = xSemaphoreCreateMutex();

#if CONFIG_QHAR_CSI_ROLE_RX
    run_rx_ap();
#elif CONFIG_QHAR_CSI_ROLE_TX
    run_tx_sta();
#else
#error "Select CONFIG_QHAR_CSI_ROLE_RX or CONFIG_QHAR_CSI_ROLE_TX"
#endif
}

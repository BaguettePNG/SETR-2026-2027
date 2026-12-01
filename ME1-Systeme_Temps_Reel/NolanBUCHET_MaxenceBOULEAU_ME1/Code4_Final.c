/* Inclusion des bibliothèques */
#include <asf.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>          // pour rand()
#include "FreeRTOS.h"
#include "task.h"
#include "semphr.h"
#include "timers.h"

#include "oled1.h"
#include "MesTemps.h"
#include "gfx_mono.h"
#include "gfx_mono_text.h"
#include "sysfont.h"

/* Connexion de la carte OLED1 sur le port EXT1 */
#define OLED1_EXT_HEADER      EXT1
static OLED1_CREATE_INSTANCE(oled1, OLED1_EXT_HEADER);

/* Priorités des tâches */
#define TASK_CLOCK_PRIORITY        (tskIDLE_PRIORITY + 4)
#define TASK_SUPERVISION_PRIORITY  (tskIDLE_PRIORITY + 3)
#define TASK_OBSERVATION_PRIORITY  (tskIDLE_PRIORITY + 2)
#define TASK_DISPLAY_PRIORITY      (tskIDLE_PRIORITY + 1)

/* Période de l'horloge */
#define HORLOGE_TASK_DELAY         1

/* Nombre de mesures à effectuer par cycle d'observation */
#define NBMES_TO_DO                5

/* Sémaphores de synchronisation (événement H), Mutex et File de messages */
static SemaphoreHandle_t SemSupervision = NULL;
static SemaphoreHandle_t SemObservation = NULL;
static SemaphoreHandle_t mutex_mode     = NULL;
static SemaphoreHandle_t mutex_oled1    = NULL;
static QueueHandle_t xQueueMeasurementResults = NULL; // {PeriodeObservation, Min, Moyenne, Max}

/* Prototypes */
void vSetupHardware(void);
void taskClock(void *pvParameters);
void taskSupervision(void *pvParameters);
void taskObservation(void *pvParameters);
void taskDisplay(void *pvParameters);

/* Types pour la machine à états */
typedef enum {
	REPOS,
	ATTENTE,
	MESURE,
	ATTENTE_MESURE,
	FIN_MESURE
} StateForObservation;

typedef enum {
	Normal,
	Observation
} Mode;

/* Variables */
static Mode mode = Normal;
static uint16_t measurementResults[4];

static uint16_t T = 0;
static uint16_t Nb_Mes = 0;
static uint16_t Duree_Att = 0;
static uint16_t MesMin = 0;
static uint16_t MesMax = 0;
static uint32_t Somme = 0;
static uint8_t  Sortie_val = 0;

/* P1 (poids 0), BP2 (poids 1), BP3 (poids 2) */
uint8_t get_entree_buttons(void)
{
	uint8_t val = 0;
	if (xSemaphoreTake(mutex_oled1, portMAX_DELAY) == pdTRUE) {
		if (oled1_get_button_state(&oled1, OLED1_BUTTON1_ID)) val |= 0x01;
		if (oled1_get_button_state(&oled1, OLED1_BUTTON2_ID)) val |= 0x02;
		if (oled1_get_button_state(&oled1, OLED1_BUTTON3_ID)) val |= 0x04;
		xSemaphoreGive(mutex_oled1);
	}
	return val;
}

/* LED1 (poids 0), LED2 (poids 1), LED3 (poids 2) */
void set_sortie_leds(uint8_t val)
{
	if (xSemaphoreTake(mutex_oled1, portMAX_DELAY) == pdTRUE) {
		oled1_set_led_state(&oled1, OLED1_LED1_ID, (val & 0x01) ? true : false);
		oled1_set_led_state(&oled1, OLED1_LED2_ID, (val & 0x02) ? true : false);
		oled1_set_led_state(&oled1, OLED1_LED3_ID, (val & 0x04) ? true : false);
		xSemaphoreGive(mutex_oled1);
	}
}

/* Commande de LED0  */
void set_etat_led0(bool observe)
{
	if (observe) {
		port_pin_set_output_level(LED_0_PIN, LED_0_ACTIVE);
		} else {
		port_pin_set_output_level(LED_0_PIN, !LED_0_ACTIVE);
	}
}

/* Initialisation matérielle */
void vSetupHardware(void)
{
	system_init();       // Initialisation matérielle SAMD21
	gfx_mono_init();     // Initialisation écran OLED (avant oled1_init)
	oled1_init(&oled1);  // Initialisation carte d'extension OLED1
	ConfigureMeasure();  // Configuration du Timer/Counter pour MesTemps
}

/************************************************************************/
/* Programme principal                                                  */
/************************************************************************/
int main(void)
{
	vSetupHardware();

	gfx_mono_draw_filled_rect(0, 0, GFX_MONO_LCD_WIDTH, GFX_MONO_LCD_HEIGHT, GFX_PIXEL_CLR);
	gfx_mono_draw_string("READY - Press SW0", 0, 0, &sysfont);

	srand(1234); // Initialisation du générateur aléatoire

	/* Création des sémaphores, mutex et file de messages */
	SemSupervision = xSemaphoreCreateBinary();
	SemObservation = xSemaphoreCreateBinary();
	mutex_mode     = xSemaphoreCreateMutex();
	mutex_oled1    = xSemaphoreCreateMutex();
	xQueueMeasurementResults = xQueueCreate(1, sizeof(measurementResults));

	/* Création des tâches */
	xTaskCreate(taskClock,       "Clock",       configMINIMAL_STACK_SIZE,     NULL, TASK_CLOCK_PRIORITY,       NULL);
	xTaskCreate(taskSupervision, "Supervision", configMINIMAL_STACK_SIZE,     NULL, TASK_SUPERVISION_PRIORITY, NULL);
	xTaskCreate(taskObservation, "Observation", configMINIMAL_STACK_SIZE * 2, NULL, TASK_OBSERVATION_PRIORITY, NULL);
	xTaskCreate(taskDisplay,     "Display",     configMINIMAL_STACK_SIZE * 3, NULL, TASK_DISPLAY_PRIORITY,     NULL);

	/* Démarrage */
	StartMeasure();
	vTaskStartScheduler();

	for (;;);
}

/************************************************************************/
/* Tâche : Horloge (Génération de l'événement périodique H à 1 ms)      */
/************************************************************************/
void taskClock(void *pvParameters)
{
	(void) pvParameters;

	for (;;)
	{
		vTaskDelay(pdMS_TO_TICKS(HORLOGE_TASK_DELAY));

		xSemaphoreGive(SemSupervision);
		xSemaphoreGive(SemObservation);
	}
}

/************************************************************************/
/* Tâche : Supervision (Scrutation du bouton SW0 / événement Start)     */
/************************************************************************/
void taskSupervision(void *pvParameters)
{
	(void) pvParameters;

	bool Start;
	bool StartPrec = false; // false = Relâché, true = Appuyé

	for (;;)
	{
		xSemaphoreTake(SemSupervision, portMAX_DELAY);

		Start = (port_pin_get_input_level(BUTTON_0_PIN) == BUTTON_0_ACTIVE);

		if ((StartPrec == false) && (Start == true) && (mode == Normal))
		{
			if (xSemaphoreTake(mutex_mode, portMAX_DELAY) == pdTRUE)
			{
				mode = Observation;

				xSemaphoreGive(mutex_mode);
			}
		}

		StartPrec = Start;
	}
}

/************************************************************************/
/* Tâche : Observation (Automate de mesure du temps de réaction)        */
/************************************************************************/
void taskObservation(void *pvParameters)
{
	(void) pvParameters;

	StateForObservation PresState = REPOS;
	StateForObservation NextState = REPOS;
	uint16_t periodeObservation_us = 0;

	for (;;)
	{
		xSemaphoreTake(SemObservation, portMAX_DELAY);

		periodeObservation_us = EndMeasure();
		StartMeasure();

		PresState = NextState;

		Mode current_mode = Normal;
		if (xSemaphoreTake(mutex_mode, portMAX_DELAY) == pdTRUE) {
			current_mode = mode;
			xSemaphoreGive(mutex_mode);
		}

		switch (PresState)
		{
			case REPOS:
			set_etat_led0(false); // Etat = Non_Observe
			set_sortie_leds(0);   // Sortie = 0

			if (current_mode == Observation)
			{
				T = 0;
				Nb_Mes = 0;
				Duree_Att = 2000 + (rand() % 1001); // rand(2s, 3s) en ms
				NextState = ATTENTE;
			}
			else
			{
				NextState = REPOS;
			}
			break;

			case ATTENTE:
			set_etat_led0(true);  // Etat = Observe
			set_sortie_leds(0);   // Sortie = 0

			if (T < Duree_Att)
			{
				T = T + 1;
				NextState = ATTENTE;
			}
			else if(T >= Duree_Att)
			{
				T = 0;
				Sortie_val = 1 + (rand() % 7);
				set_sortie_leds(Sortie_val);
				NextState = MESURE;
			}
			break;

			case MESURE:
			{
				set_etat_led0(true);
				uint8_t entree = get_entree_buttons();

				if (entree != Sortie_val)
				{
					T = T + 1;
					NextState = MESURE;
				}
				else
				{
					if (Nb_Mes == 0 && (entree == Sortie_val))
					{
						MesMin = T;
						MesMax = T;
						Somme  = T;
						Nb_Mes = Nb_Mes + 1;
						set_sortie_leds(0);
						NextState = ATTENTE_MESURE;
					}
					else if ((Nb_Mes != 0) && (Nb_Mes != NBMES_TO_DO - 1) && (entree == Sortie_val))
					{
						if (T < MesMin) MesMin = T;
						if (T > MesMax) MesMax = T;
						Somme  = Somme + T;
						Nb_Mes = Nb_Mes + 1;
						set_sortie_leds(0);
						NextState = ATTENTE_MESURE;
					}
					else if((Nb_Mes == NBMES_TO_DO - 1) && (entree == Sortie_val))
					{
						if (T < MesMin) MesMin = T;
						if (T > MesMax) MesMax = T;
						Somme  = Somme + T;
						Nb_Mes = Nb_Mes + 1;

						measurementResults[0] = periodeObservation_us;
						measurementResults[1] = MesMin;
						measurementResults[2] = (uint16_t)(Somme / NBMES_TO_DO);
						measurementResults[3] = MesMax;

						xQueueSend(xQueueMeasurementResults, &measurementResults, 0);

						set_sortie_leds(0);
						set_etat_led0(false);
						NextState = FIN_MESURE;
					}
				}
				break;
			}

			case ATTENTE_MESURE:
			set_sortie_leds(0);  // Sortie = 0
			set_etat_led0(true); // Etat = Observe

			if (get_entree_buttons() == 0)
			{
				T = 0;
				Duree_Att = 2000 + (rand() % 1001);
				NextState = ATTENTE;
			}
			break;

			case FIN_MESURE:
			set_sortie_leds(0);   // Sortie = 0
			set_etat_led0(false); // Etat = Non_Observe

			if (get_entree_buttons() == 0)
			{
				if (xSemaphoreTake(mutex_mode, portMAX_DELAY) == pdTRUE) {
					mode = Normal;
					xSemaphoreGive(mutex_mode);
				}
				NextState = REPOS;
			}
			break;
		}
	}
}

/************************************************************************/
/* Tâche : Affichage (Réception de la file Résultat et affichage OLED)  */
/************************************************************************/
void taskDisplay(void *pvParameters)
{
	(void) pvParameters;
	char buf[24];
	uint16_t receivedResults[4];

	for (;;)
	{
		/* Attente d'un nouveau résultat dans la file */
		if (xQueueReceive(xQueueMeasurementResults, &receivedResults, portMAX_DELAY) == pdTRUE)
		{
			if (xSemaphoreTake(mutex_oled1, portMAX_DELAY) == pdTRUE)
			{
				gfx_mono_draw_filled_rect(0, 0, GFX_MONO_LCD_WIDTH, GFX_MONO_LCD_HEIGHT, GFX_PIXEL_CLR);

				snprintf(buf, sizeof(buf), "Per: %u us", receivedResults[0]);
				gfx_mono_draw_string(buf, 0, 0, &sysfont);

				snprintf(buf, sizeof(buf), "Min: %u ms", receivedResults[1]);
				gfx_mono_draw_string(buf, 0, 8, &sysfont);

				snprintf(buf, sizeof(buf), "Moy: %u ms", receivedResults[2]);
				gfx_mono_draw_string(buf, 0, 16, &sysfont);

				snprintf(buf, sizeof(buf), "Max: %u ms", receivedResults[3]);
				gfx_mono_draw_string(buf, 0, 24, &sysfont);

				xSemaphoreGive(mutex_oled1);
			}
		}
	}
}
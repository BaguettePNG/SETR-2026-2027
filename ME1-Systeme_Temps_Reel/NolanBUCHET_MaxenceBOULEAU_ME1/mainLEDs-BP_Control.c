/*-----------------------------------------------------------------------------
Inclusion des bibliothèques
-----------------------------------------------------------------------------*/
#include <asf.h>
#include <stdio.h>
#include <string.h>
#include "FreeRTOS.h"
#include "task.h"
#include "semphr.h"
#include "timers.h"
#include "oled1.h"

/* Définition de prototypes généraux */
void vSetupHardware(void);
/*-----------------------------------------------------------*/

//! Extension header for the OLED1 Xplained Pro
#define OLED1_EXT_HEADER EXT1 /* définition de la connexion de la carte OLED1 sur l'extension 1 de la carte SAMD21 */

static OLED1_CREATE_INSTANCE(oled1, OLED1_EXT_HEADER);
/*-----------------------------------------------------------*/

/*-----------------------------------------------------------------------------
Déclaration des priorités des tâches
-----------------------------------------------------------------------------*/
#define CLOCK_TASK_PRIORITY      ( tskIDLE_PRIORITY + 3 )
#define LEDCONTROL_TASK_PRIORITY ( tskIDLE_PRIORITY + 1 )

/*-----------------------------------------------------------------------------
Déclaration des sémaphores
-----------------------------------------------------------------------------*/
xSemaphoreHandle xSem_H1 = NULL; // Pour réveiller LEDControl

/*-----------------------------------------------------------------------------
Déclaration de files de message
-----------------------------------------------------------------------------*/
// xQueueHandle MyMessageQ;

/*-----------------------------------------------------------------------------
Déclaration de timers
-----------------------------------------------------------------------------*/
// xTimerHandle MyTimer;

/*-----------------------------------------------------------------------------
Déclaration de constantes et de variables globales
-----------------------------------------------------------------------------*/
#define HORLOGE_TASK_DELAY 250

/*-----------------------------------------------------------------------------
Déclaration des tâches
-----------------------------------------------------------------------------*/
void vCodeClock( void * pvParameters );
void vCodeLEDControl( void * pvParameters );

/********************************************************
Fonctions primitives FreeRTOS hook/callback
*********************************************************/

/************************************************************************
Déclaration de la fonction d'initialisation matérielle
************************************************************************/
void vSetupHardware(void)
{
    system_init();          // Initialisation matérielle
    oled1_init(&oled1);     // Initialisation de la carte OLED1
}

/********************************----------------------------------------------
Programme principal
******************************************************************************/
int main(void)
{
    // Initialisation du matériel
    vSetupHardware();

    // Création des sémaphores
    xSem_H1 = xSemaphoreCreateBinary();

    // Création des tâches
    xTaskCreate(vCodeClock, (const char *) "Clock", configMINIMAL_STACK_SIZE, NULL, CLOCK_TASK_PRIORITY, NULL);
    xTaskCreate(vCodeLEDControl, (const char *) "LEDControl", configMINIMAL_STACK_SIZE, NULL, LEDCONTROL_TASK_PRIORITY, NULL);

    // Lancement de l'ordonnanceur
    vTaskStartScheduler();
    
    // Le programme ne devrait jamais arriver ici
    return 0;
}

/***************************************
Déclaration du code des tâches
****************************************/

/***************************************
Tâche : Clock
****************************************/
void vCodeClock(void *pvParameters)
{
    for(;;)
    {
        vTaskDelay(HORLOGE_TASK_DELAY);
        xSemaphoreGive(xSem_H1);
    }
}

/***************************************
Code tâche : LEDControl
****************************************/
void vCodeLEDControl(void *pvParameters)
{
    /* Déclaration de variables locales de la tâche */
    bool Blink;
    int Value;
    bool BP1, BP2, BP3;

    /* Initialisation des variables locales */
    Blink = false;
    Value = 0;

    for (;;)
    {
        /* Attente du sémaphore d'éveil */
        xSemaphoreTake(xSem_H1, portMAX_DELAY);

        /* Cycle H */
        // Blink LED 0 sur la carte SAMD21
        if (Blink == false) {
            port_pin_set_output_level(LED_0_PIN, LED_0_ACTIVE);
            Blink = true;
        } else {
            port_pin_set_output_level(LED_0_PIN, !LED_0_ACTIVE);
            Blink = false;
        }

        // Augmentation de la valeur
        Value = (Value + 1) % 8;

        // Récupération des états des boutons poussoirs sur l'OLED1
        BP1 = oled1_get_button_state(&oled1, OLED1_BUTTON1_ID);
        BP2 = oled1_get_button_state(&oled1, OLED1_BUTTON2_ID);
        BP3 = oled1_get_button_state(&oled1, OLED1_BUTTON3_ID);

        // Affichage de la valeur sur les LEDs de l'OLED1 selon l'état des boutons
        if ((BP1 == false) && ((Value % 2) > 0))
            oled1_set_led_state(&oled1, OLED1_LED1_ID, true);
        else 
            oled1_set_led_state(&oled1, OLED1_LED1_ID, false);

        if ((BP2 == false) && ((Value % 4) > 1))
            oled1_set_led_state(&oled1, OLED1_LED2_ID, true);
        else 
            oled1_set_led_state(&oled1, OLED1_LED2_ID, false);

        if ((BP3 == false) && (Value > 3))
            oled1_set_led_state(&oled1, OLED1_LED3_ID, true);
        else 
            oled1_set_led_state(&oled1, OLED1_LED3_ID, false);
    }
}
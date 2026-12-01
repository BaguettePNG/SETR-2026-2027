/* Inclusion des bibliothèques */
#include <asf.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>         // pour rand()
#include "FreeRTOS.h"
#include "task.h"
#include "semphr.h"
#include "timers.h"

#include "oled1.h"
#include "MesTemps.h"
#include "gfx_mono.h"
#include "gfx_mono_text.h"
#include "sysfont.h"

#define HORLOGE_TASK_PRIORITY    ( tskIDLE_PRIORITY + 3 )    
#define OLED_TASK_PRIORITY       ( tskIDLE_PRIORITY + 1 )

#define HORLOGE_TASK_DELAY       1

SemaphoreHandle_t Sem = NULL; 

void vCodeHorloge(void * pvParameters);  
void vOledControl(void * pvParameters); 

void vSetupHardware(void)
{
    system_init(); // Initialisation matérielle
}

int main(void)
{
    // Initialisation du matériel de base
    vSetupHardware();
    
    // Init OLED et Mesures avant de lancer l'OS
    gfx_mono_init();
    ConfigureMeasure();

    // Création du sémaphore binaire
    Sem = xSemaphoreCreateBinary();
    
    if (Sem != NULL)
    {
        // Création des tâches
        xTaskCreate(vCodeHorloge, "Horloge", configMINIMAL_STACK_SIZE, NULL, HORLOGE_TASK_PRIORITY, NULL);
        xTaskCreate(vOledControl, "Oled", configMINIMAL_STACK_SIZE, NULL, OLED_TASK_PRIORITY, NULL);
    }
    
    // Lancement de l'ordonnanceur
    vTaskStartScheduler();
    
    // Sécurité au cas où l'ordonnanceur échoue à démarrer (manque de heap)
    for(;;);
}

/***************************************
    Tâche : Horloge 
****************************************/
void vCodeHorloge(void * pvParameters) 
{ 
    (void) pvParameters; // Évite les warnings de paramètre non utilisé

    for( ;; ) 
    { 
        vTaskDelay(pdMS_TO_TICKS(HORLOGE_TASK_DELAY)); // Utilisation de pdMS_TO_TICKS pour plus de portabilité
        xSemaphoreGive(Sem); 
    } 
}

/***************************************
    Tâche : OledControl
****************************************/
void vOledControl(void * pvParameters)
{
    (void) pvParameters;
    
    uint16_t value = 0;          // Utilisez uint16_t car EndMeasure() retourne un uint16_t
    char str_buffer[20];         // Tableau pour stocker la chaîne de caractères à afficher

    for (;;)
    {
        if (xSemaphoreTake(Sem, portMAX_DELAY) == pdTRUE)
        {
            value = EndMeasure(); 
			StartMeasure();      
			
            sprintf(str_buffer, "Periode : %u us", value);
            //snprintf(str_buffer, sizeof(str_buffer), "%u", value);

            gfx_mono_draw_string(str_buffer, 0, 12, &sysfont);
        }
    }
}
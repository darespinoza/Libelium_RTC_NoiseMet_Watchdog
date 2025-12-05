/* Codigo para realizar mediciones de ruido durante un tiempo especificado en minutos. 
 *  Realizar promedio logaritmico con las muestras disponibles. 
 *  Lectura de temperatura, humedad y presion del sensor BME.
 *  Enviar datos por 4G.
 *  
 *  Version:           1.8
 *  Implementation:    Dario Espinoza S.
 */

// Librerias usadas
#include <WaspSensorCities_PRO.h>
#include <WaspFrame.h>
#include <Wasp4G.h>
#include <math.h>
#include <string.h>

// Instancia de sensor BME temp, hum, pres
bmeCitiesSensor bme(SOCKET_C);

// Variables globales para almacenar lecturas de sensores
float temperature;
float humidity;
float pressure;
float leqdBa;
// Variables de calculo de promedio logaritmico de ruido
float sumdBlog = 0;   // Sumatoria de muestras
int cntdB = 0;        // Contador de muestras

// Variables globales para tiempo
unsigned long epochNow;   // Hora actual
unsigned long epochMnt;   // Hora finalizacion de muestreo
int samplingMins = 10;     // Minutos de muestreo de ruido y entre muestras BME
int wdMinutes = 20;       // Minutos Watchdog (Debe ser mayor a la iteracion de loop) estimado 12 min

// Banderas para controlar procesamiento
boolean startNewIter = true;    // Iniciar iteracion
boolean noiseEnabled = true;    // Activar/desctivar mediciones de ruido
boolean doNoiseAvg = false;     // Tomar muestras RUIDO mientras tiempo establecido
boolean readBME = false;        // Leer datos BME
boolean sendToServer = false;   // Enviar lecturas al servidor    
boolean unsetWD = false;        // Desactivar watchdog para finalizar iteracion

// Banderas para visualizacion
boolean noiseView = false;      // Visualizacion de datos de ruido en monitor serial

// Variables para controlar envio usando 4G
uint16_t max4Gatt = 3;    // Numero de intentos para realizar envios
uint16_t time4Gatt = 1;  // Tiempo en segundos para esperar entre intentos de reenvios

//EDITAR - IDENTIFICADOR DE NODO
char node_ID[] = "SCP01";
char node_Ubc[] = "Test IERSE";

// Mobile operator paramenters
//char apn[] = "internet4gd.gdsp";
//char apn[] = "internet.tuenti.ec";
char apn[] = "m2m.movistar.ec";
char login[] = "movistar";
char password[] = "movistar";

// UDA - IERSE Server settings
char host[] = "192.188.47.43";
uint16_t port = 80;

// Debug flag, set to 1 if you want to see the complete process
//#define debug_flag 0
  
/*First configuration of the unit, it is only executed once
* Parameters: void
* Return: void
*/
void setup(){
  USB.ON(); 
  USB.println("************************************************");
  USB.println("*       Universidad del Azuay - IERSE          *");
  USB.println("************************************************");
  USB.println("* v1.8 | Noise, Met, Watchdog, RTC, 4G         *");
  USB.println("************************************************");
 
  // Powers RTC up, init I2C bus and read initial values
  RTC.ON();
}

/* Main loop
 * Parameters: void
 * Return: void
 */
void loop(){  
  // Transcurrir tiempo
  RTC.getTime();
  
  // Obtener hora actual
  epochNow = RTC.getEpochTime((int)RTC.year, (int)RTC.month, (int)RTC.date, (int)RTC.hour, (int)RTC.minute, (int)RTC.second);
  
  // Iniciar iteracion
  if(startNewIter){
    // Blinking LEDs - New Iteration
    Utils.blinkLEDs(100);
    Utils.blinkLEDs(100);
    Utils.blinkLEDs(100);
    Utils.blinkLEDs(100);
    Utils.blinkLEDs(100);
    
    USB.println("________________________________________________");
    USB.println("********* New Iteration Started ****************");
    USB.printf("Nodo: %s \n", node_ID);
    USB.printf("Ubicacion: %s \n", node_Ubc);
    USB.printf("Tiempo de muestreo: %d minutos \n", samplingMins);
    USB.printf("Intentos reenvio 4G: %d \n", max4Gatt);
    USB.printf("Tiempo espera para reenvio: %d segundos\n", time4Gatt);
    USB.printf("Watchdog time: %d minutos \n", wdMinutes);
    USB.println("************************************************");
    
    // Establecer Watchdog para reiniciar en caso de que P&S se cuelgue
    RTC.setWatchdog(wdMinutes);
    USB.println(F("[INFO] WATCHDOG: Settings "));
    USB.println(RTC.getWatchdog());

    // Show the remaining battery level
    USB.println(F("[INFO] BATTERY:"));
    USB.print(F("Battery Level: "));
    USB.print(PWR.getBatteryLevel(),DEC);
    USB.print(F(" %"));
    // Show the battery Volts
    USB.print(F(" | Battery (Volts): "));
    USB.printFloat(PWR.getBatteryVolts(),2);
    USB.println(F(" V"));
    USB.println("************************************************");

    // Calcular tiempo de muestreo
    epochMnt = addMinutesToNow(epochNow, samplingMins);

    // Mostrar tiempo de muestreo de ruido
    if (noiseEnabled) {
      USB.println(F("[INFO] NOISE: Measuring time"));     
      USB.printf("Now: %s \n", RTC.getTime());
      USB.printf("Measuring noise (SLOW), %d minutes... \n", samplingMins); 
    }    
    
    // Cambiar estado de banderas para continuar iteracion
    startNewIter = false;
    doNoiseAvg = true;
    readBME =  false;
    sendToServer = false;
    unsetWD =  false;
    delay(100);
  }

  // Verificar que la hora actual es menor a hora final de muestreo
  if(epochNow <= epochMnt){
    doNoiseAvg = true;
  }else{
    // Cambiar estado de banderas para continuar iteracion
    startNewIter = false;
    doNoiseAvg = false;
    readBME = true;
    sendToServer = false;
    unsetWD =  false;
  }

  /* Calcular Noise Logaritmo*/
  if(doNoiseAvg && noiseEnabled){
      noise.configure();
      measureNoise();
  }

  /* Leer sensor BME y calcular promedio logaritmico ruido */
  if (readBME){
    // Si se activa sensor de ruido
    if (noiseEnabled){
      USB.printf("Numero de muestras: %d \n", cntdB);

      /* Calculo de promedio logaritmico*/
      if (cntdB > 0){
        leqdBa = 10*log10(sumdBlog/cntdB);
        USB.printf("Promedio log ruido: ");
        USB.printFloat(leqdBa, 2);
        USB.println(" dB");
      }else{
        USB.println("There are no noise data, f**k :|");
        leqdBa = 0;
      }
      // Encerar variables de calculo
      sumdBlog = 0;
      cntdB = 0;
    }
    
    /* Leer sensor BME*/
    readSensorBME();
    
    // Cambiar estado de banderas para continuar iteracion
    startNewIter = false;
    doNoiseAvg = false;
    readBME = false;
    sendToServer = true;
    unsetWD =  false;
    delay(100);
  }

  /* Enviar datos a servidor */
  if (sendToServer){

    // Enviar datos via red GSM
    sendData();
    
    // Cambiar estado de banderas para continuar iteracion
    startNewIter = true;
    doNoiseAvg = false;
    readBME = false;
    sendToServer = false;
    unsetWD =  true;
  }

  /* Reiniciar watchdog setting */
  if (unsetWD){
    /* Desactivar watchdog, el proceso se termino correctamente
     * Watchdog se reinicia en siguiente iteracion
     */
    USB.println("[INFO] WATCHDOG: Unsetting");
    RTC.unSetWatchdog();
    USB.println("Done!");
    USB.println("________________________________________________");

    // Preparar banderas para nueva iteracion
    startNewIter = true;
    doNoiseAvg = false;
    readBME = false;
    sendToServer = false;
    unsetWD =  false;
    delay(100);
  }
}

uint8_t registerWaspmote(){
  _4G.set_APN(apn, login, password);
  USB.println("[INFO] COMMUNICATION: APN Settings");
  _4G.show_APN(); 
  uint8_t error_init = _4G.ON();
  return(error_init);
}


/* Funcion para suma de valores de ruido
 * Si el sensor no esta disponible se anade cero a la sumatoria
 */
void measureNoise(){
  /* Get a new measure of the SPLA from the noise sensor */
  int status = noise.getSPLA(SLOW_MODE);
  float dBAnow;

  if (status == 0){
  
    // Suma aplicando logaritmos
    dBAnow = roundf(noise.SPLA*100)/100;
    sumdBlog += pow(10, dBAnow/10); 
    
    /* Aumentar contador de mediciones*/
    cntdB++;

    if (noiseView){
      USB.printf("[INFO] NOISE: Muestra #%d ", cntdB);
      USB.printFloat(dBAnow, 2);
      USB.printf(" dbA \n");
    }
    
  }else{
    if (noiseView){
      USB.println(F("[CITIES PRO] Communication error. No response from the audio sensor (SLOW)"));    
    }
    sumdBlog += 0;
  }
}

/* Funcion para leer los valores de Temp, Hum y Pres
 * Enciende el sensor BME, guarda sus valores y lo apaga
 */
void readSensorBME(){
  USB.println(F("[INFO] BME: Reading sensors "));

  // Encender sensor
  bme.ON();
  
  // Leer valores temp, hum, pres
  temperature = bme.getTemperature();
  humidity = bme.getHumidity();
  pressure = bme.getPressure();

  // Mostrar los valores leidos
  USB.printf("Temperatura: ");
  USB.printFloat(temperature, 2);
  USB.println(" C");
  USB.printf("Humedad: ");
  USB.printFloat(humidity, 2);
  USB.println(" %");
  USB.printf("Presion: ");
  USB.printFloat(pressure, 2);
  USB.println(" Pa");
  
  /*Apagar sensor*/
  bme.OFF();
}

/* Funcion que retorna el tiempo actual en formato epoch
 * y sumando los minutos especificados en la la variable 
 * global [samplingMins]
 */
unsigned long addMinutesToNow(unsigned long myEpoch, int minutes){
  // Aumentar minutos al tiempo actual
  unsigned long epochR = epochNow + 60 * minutes;
  timestamp_t   time;

  // Break Epoch time into UTC time
  RTC.breakTimeAbsolute(epochR, &time); 
  USB.printf("Next iteration starts in %d minutes. At %d/%d/%d %d:%d:%d\n", minutes, time.year, time.month, time.date, time.hour, time.minute, time.second);

  return epochR;
}

/* Send the data collected from the sensors using the 4G module
* Parameters: void
* Return: void
*/
void sendData(){
  // Create frame
  USB.println(F("[INFO] COMMUNICATION Create frame "));
  
  // Set the Waspmote ID
  frame.setID(node_ID);
  // Create new frame (ASCII)
  frame.createFrame(ASCII);
  // Add Battery
  frame.addSensor(SENSOR_BAT, PWR.getBatteryLevel());
  // Add Board Sensors fields
  if (noiseEnabled){
    frame.addSensor(SENSOR_CITIES_PRO_NOISE, leqdBa);  
  }
  frame.addSensor(SENSOR_CITIES_PRO_TC, temperature);
  frame.addSensor(SENSOR_CITIES_PRO_HUM, humidity);
  frame.addSensor(SENSOR_CITIES_PRO_PRES, pressure);
  
  // Print frame
  frame.showFrame();

  // HTTP Request
  HTTPRequest();
}

/* Send the composed frame using HTTP Post method
* Parameters: void
* Return: void
*/
void HTTPRequest(){

  boolean attempt4GSend = true;
  uint16_t attNow = 0;
  uint8_t error;
  uint8_t error_init = registerWaspmote();
  
  USB.println("[INFO] COMUNICATION: Sending data using 4G...");
   
  // Comprobar si se prende el modulo 4G
  if (error_init == 0){
    
    // Intentar por las veces especificadas en la variable global [max4Gatt]
    while(attempt4GSend){
      // Send the request - HTTP POST
      delay(100);
      error = _4G.sendFrameToMeshlium(host, port, frame.buffer, frame.length);
      
      // Check the answer of HTTP POST
      if(error == 0){
        /* Envio realizado, salir de loop*/
        USB.printf("Envio exitoso. HTTP code: ");
        USB.println(_4G._httpCode);
        USB.printf("Server response: ");
        USB.println(_4G._buffer, _4G._length);

        attempt4GSend = false;
      }else{
        USB.printf("[INFO] COMMUNICATION: Fallo envio, reintentando en %d segundos. Error: %d \n", time4Gatt, error);

        // Reiniciar 4G
        _4G.OFF();
        delay(1000*time4Gatt);
        _4G.ON();
        attNow ++;

        // Si se ha superado el numero de intentos de envio terminar bucle
        if(attNow >= max4Gatt){
          attempt4GSend = false;
          USB.println("[INFO] COMMUNICATION: Se ha superado el numero de intentos de envio :(");
        }

        // If debug mode print error flag
        #if debug_flag != 0
          USB.print(F("[DEBUG] Sending error code: "));
          USB.println(error, DEC);
        #endif
      }
    }
  }else{
    // Problem with the communication with the 4G module
    USB.print(F("[ERROR] COMMUNICATION: HTTP SEND, 4G not started. Error code "));
    USB.println(error_init, DEC);
  }

  _4G.OFF();
}

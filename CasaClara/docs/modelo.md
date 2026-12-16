# Casa Clara · acuerdos para el piloto

Un hogar de seis integrantes, importes en quetzales y fechas de Guatemala. La pregunta principal es quién cumplió, cuánto falta y para cuándo. La librería sigue llevando sus propios servicios básicos. No se solicitan saldos bancarios, salario, fotos ni boletas para participar.

## Qué registrar

| Acceso rápido | Datos mínimos | Resultado |
|---|---|---|
| Mi cuota | Monto, responsable | Se aplica al compromiso del mes elegido cuando se confirma |
| Otro aporte | Monto, para quién y propósito | Se reporta aparte. No anticipa otro mes |
| Combustible | Vehículo y monto | Se atribuye a quien realizó la carga. La aplicación pregunta solo si afecta la cuota o el fondo |
| Mantenimiento | Vehículo, concepto y monto | Historial independiente de gasolina |
| Préstamo | Quién debe a quién, capital pendiente y fecha | Saldo por cobrar o pagar. Cada abono distingue capital de cargos |
| Pago de obligación | Concepto, monto y procedencia | Disminuye el pendiente solo por el importe confirmado |

El teléfono propone usuario y fecha. Se pueden corregir antes de confirmar. Quien registra puede ser distinto de quien hizo el pago. Si mamá registra que Jair echó Q75, el historial conserva ambos nombres. Si se pagó con el fondo de la casa, los Q75 cuentan para el vehículo y no como contribución personal de Jair.

Un aporte extra para mamá puede ser apoyo personal o dinero destinado a la casa. Solo el segundo debe aumentar la cobertura de gastos familiares. El piloto conserva el destinatario y concepto. Antes de calcular excedentes en producción hace falta separar estos destinos explícitamente, distinguir dinero reservado y descontar gastos familiares sin presupuesto.

## Clases del primer modelo local

```mermaid
classDiagram
    Integrante "1" --> "*" Compromiso : asume
    Integrante "1" --> "*" Movimiento : registra
    Integrante "1" --> "*" Movimiento : paga
    Integrante "0..1" --> "*" Movimiento : recibe
    Integrante "0..1" --> "*" Movimiento : confirma
    Vehiculo "0..1" --> "*" Movimiento : identifica
    Compromiso "0..1" --> "*" Movimiento : reconoce aporte
    Obligacion "0..1" --> "*" Movimiento : recibe pago
    Prestamo "0..1" --> "*" Movimiento : recibe abono
    class Compromiso {
        mes
        modalidad
        meta
        vence
    }
    class Obligacion {
        concepto
        mes
        importe
        cumplimiento
        vence
    }
    class Movimiento {
        clave_unica
        fecha
        creado_utc
        clase
        importe
        tratamiento
        estado
        confirmado_utc
        abono_capital
    }
    class Prestamo {
        acreedor
        deudor
        capital_inicial
        fecha
    }
```

Un movimiento puede reconocer una cuota y pagar una obligación simultáneamente. El combustible es una clasificación del mismo pago. Sumar el reporte de combustible al reporte de pagos duplicaría el gasto. Un compromiso individual y una obligación de la casa se miden por separado. Un gasto pagado por adelantado con dinero propio y pendiente de reembolso necesita una cuenta por cobrar, nunca una segunda salida al devolverlo.

## Flujo de combustible propuesto

```mermaid
flowchart TD
  A[Escribir, hablar o tocar Gasolina] --> B{Vehículo y monto claros}
  B -->|No| C[Preguntar el dato faltante]
  C --> B
  B -->|Sí| D[Mostrar persona, vehículo, monto y fecha]
  D --> E{Tratamiento}
  E -->|Solo registro| F[Guardar estadística]
  E -->|Dinero de casa| G[Aplicar al gasto familiar]
  E -->|Extra o cuota| H[Pedir aprobación del responsable]
  H -->|Aprobado| I[Reconocer aporte y pago una vez]
  H -->|Rechazado| J[Dejar motivo y permitir corregir]
  I --> F
  G --> F
```

Si solo hay una moto habitual se propone en pantalla. Si hay dos y el audio dice «la moto», se pregunta cuál. Q gastados y número de cargas no permiten deducir quién usa más la moto. Litros y kilometraje serían opcionales para analizar rendimiento después.

## Confirmar a distancia y en persona

```mermaid
sequenceDiagram
    actor H as Integrante
    participant W as Worker
    actor R as Responsable
    H->>W: Entrega, monto y propósito
    W->>R: Solicitud pendiente
    alt A distancia
        R->>W: Confirmar recepción
    else Presencial
        R->>W: Reconocer entrega y solicitar QR
        W-->>R: QR temporal de la entrega
        R-->>H: Mostrar QR
        H->>W: Escanear
    end
    W->>W: Validar participantes y confirmar solo si sigue pendiente
    W-->>H: Recibo con fecha de entrega y confirmación
    W-->>R: Movimiento confirmado
```

Para puntualidad se usa la fecha de entrega reconocida por ambas partes. Si la cuota vence el 5 y se entrega el 5 pero se confirma el 7, se considera puntual. Si se abona en partes, importa la fecha en que se reúne el total exigido. La fecha del registro nunca se sustituye.

## Alcance y siguientes entregas

1. Modelo local implementado para probar un hogar, importes en centavos, compromisos por mes, obligaciones, entregas, combustible, mantenimiento y abonos. Los préstamos se registran como saldos pendientes sin simular ingresos. Los datos de pruebas son ficticios.
2. Antes del piloto real, incorporar espacios privados, autenticación, permisos, destinos, bitácora de reversiones, distribución de un pago entre varias cuotas y reglas recurrentes con inicio, fin, porcentaje sugerido y vencimiento. No marcar como moroso un aporte voluntario. Un valor flexible requiere aceptación de la diferencia.
3. PWA y API en Cloudflare Workers con D1. Probar las migraciones en D1 de desarrollo. Los recordatorios deben detenerse al cumplir y deduplicarse por persona, período y aviso. Si la meta mensual ya se cubrió pero falta pagar el terreno, el aviso del terreno sigue vigente.
4. QR y confirmación remota, luego bot de texto y voz. Un mensaje produce una propuesta. No marcar como confirmado un aporte solo por mencionar el nombre de alguien. Enviar datos privados exclusivamente por el canal privado vinculado. No publicar salarios ni préstamos personales en el grupo.


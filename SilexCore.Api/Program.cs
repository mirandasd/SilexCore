using FluentValidation;
using SilexCore.Api.ErrorHandling;
using SilexCore.Api.Filters;
using Karin.Persistence.Dapper;
using Microsoft.AspNetCore.Diagnostics;
using SilexCore.Api;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddInfrastructure(builder.Configuration);
builder.Services.AddDapperSqlExecutor();
builder.Services.AddApiAuthentication(builder.Configuration);
builder.Services.AddValidatorsFromAssemblyContaining<ValidationFilter<object>>();

var allowedOrigins = builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>() ?? [];
builder.Services.AddCors(options =>
{
    options.AddPolicy("SilexApp", policy =>
    {
        policy.WithOrigins(allowedOrigins)
              .AllowAnyHeader()
              .AllowAnyMethod();
    });
});

// Add services to the container.
// Learn more about configuring OpenAPI at https://aka.ms/aspnet/openapi
builder.Services.AddOpenApi();


var app = builder.Build();

// Configure the HTTP request pipeline.
if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
}

app.UseExceptionHandler(errorApp =>
{
    // Sin esto, una excepción sin capturar se resuelve como un 500 sin headers de CORS
    // (ASP.NET Core los limpia al resetear la respuesta), y el navegador lo reporta como
    // "NetworkError" en vez de un 500 normal -- pasó con /api/certificados/estado.
    errorApp.Run(async context =>
    {
        var origin = context.Request.Headers.Origin.ToString();
        if (!string.IsNullOrEmpty(origin) && allowedOrigins.Contains(origin))
        {
            context.Response.Headers.AccessControlAllowOrigin = origin;
        }

        // Sin esto, una excepción que ningún endpoint atrapó (bug real, no una
        // validación de negocio) desaparecía sin dejar rastro: no llegaba a la
        // bitácora (esa la llaman los endpoints a mano en su catch) ni a ningún
        // log -- el cliente veía el mensaje genérico de abajo y no quedaba
        // ninguna forma de saber qué pasó.
        var excepcion = context.Features.Get<IExceptionHandlerFeature>()?.Error;

        // Un rechazo de negocio de un procedimiento almacenado (SIGNAL) no es un fallo del
        // sistema: se le devuelve a la persona su mensaje, con un 400.
        var reglaDeNegocio = excepcion is null ? null : ErroresHttp.MensajeDeReglaDeNegocio(excepcion);
        if (reglaDeNegocio is not null)
        {
            context.Response.ContentType = "application/json";
            context.Response.StatusCode = StatusCodes.Status400BadRequest;
            await context.Response.WriteAsJsonAsync(new { mensaje = reglaDeNegocio });
            return;
        }

        if (excepcion is not null)
        {
            var bitacora = context.RequestServices.GetService<IBitacoraService>();
            if (bitacora is not null)
            {
                await bitacora.RegistrarErrorBitacoraAsync(
                    $"Excepción no controlada en {context.Request.Method} {context.Request.Path}: {excepcion}", string.Empty);
            }
        }

        context.Response.ContentType = "application/json";
        context.Response.StatusCode = StatusCodes.Status500InternalServerError;
        await context.Response.WriteAsJsonAsync(new { mensaje = "Ocurrió un error interno. Intente de nuevo más tarde." });
    });
});

app.UseHttpsRedirection();

app.UseCors("SilexApp");

app.UseAuthentication();
app.UseAuthorization();

app.MapEndpointModules();


// La fecha de emisión de facturas/notas/recepciones sale del reloj de este servidor y de la base de datos:
// si no están en hora de Costa Rica, Hacienda puede rechazar documentos con fecha "en el futuro".
var desfase = TimeZoneInfo.Local.GetUtcOffset(DateTime.Now);
if (!ZonaHoraria.EsHoraDeCostaRica(desfase))
{
    app.Logger.LogWarning("El servidor no está en hora de Costa Rica (UTC{Desfase}); las fechas de emisión de los documentos saldrían desfasadas. Configure TZ=America/Costa_Rica.", desfase);
}

app.Run();



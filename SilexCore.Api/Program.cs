using Karin.Persistence.Dapper;
using SilexCore.Api;
using SilexCore.Infrastructure;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddInfrastructure(builder.Configuration);
builder.Services.AddDapperSqlExecutor();
builder.Services.AddApiAuthentication(builder.Configuration);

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


app.Run();



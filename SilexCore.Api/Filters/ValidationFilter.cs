using FluentValidation;

namespace SilexCore.Api.Filters;

// Valida el cuerpo de un endpoint con su IValidator<T> (FluentValidation) antes de
// que llegue al handler. La respuesta usa `mensaje` -- la clave que ya lee
// silex-app para mostrar errores -- con todos los problemas juntos, y `errores`
// con la lista por separado.
public class ValidationFilter<T> : IEndpointFilter where T : class
{
    // false = cuerpo opcional (ej. POST .../notificar acepta body vacío): sin cuerpo se
    // deja pasar; con cuerpo, se valida igual.
    protected virtual bool CuerpoRequerido => true;

    public async ValueTask<object?> InvokeAsync(EndpointFilterInvocationContext context, EndpointFilterDelegate next)
    {
        var argumento = context.Arguments.FirstOrDefault(a => a is T) as T;

        if (argumento is null)
        {
            return CuerpoRequerido
                ? Results.BadRequest(new { mensaje = "El cuerpo de la solicitud no puede estar vacío." })
                : await next(context);
        }

        var validador = context.HttpContext.RequestServices.GetService<IValidator<T>>();
        if (validador is not null)
        {
            var resultado = await validador.ValidateAsync(argumento, context.HttpContext.RequestAborted);
            if (!resultado.IsValid)
            {
                var errores = resultado.Errors.Select(e => e.ErrorMessage).Distinct().ToList();
                return Results.BadRequest(new { mensaje = string.Join(" ", errores), errores });
            }
        }

        return await next(context);
    }
}

public class ValidationFilterOpcional<T> : ValidationFilter<T> where T : class
{
    protected override bool CuerpoRequerido => false;
}

public static class ValidationFilterExtensions
{
    public static RouteHandlerBuilder Validar<T>(this RouteHandlerBuilder builder) where T : class
        => builder.AddEndpointFilter<ValidationFilter<T>>();

    public static RouteHandlerBuilder ValidarSiHayCuerpo<T>(this RouteHandlerBuilder builder) where T : class
        => builder.AddEndpointFilter<ValidationFilterOpcional<T>>();
}

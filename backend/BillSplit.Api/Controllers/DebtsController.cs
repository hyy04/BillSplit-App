using System.Security.Claims;
using BillSplit.Application.DTOs;
using BillSplit.Application.Interfaces;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace BillSplit.Api.Controllers;

[ApiController]
[Route("api/[controller]")]
[Authorize]
public class DebtsController : ControllerBase
{
    private readonly IDebtService _debtService;

    public DebtsController(IDebtService debtService)
    {
        _debtService = debtService;
    }

    private Guid GetCurrentUserId()
    {
        var idClaim = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
        return Guid.Parse(idClaim!);
    }

    [HttpPost("split")]
    public async Task<IActionResult> SplitExpense([FromBody] SplitExpenseRequestDto request)
    {
        var userId = GetCurrentUserId();
        var (success, message, debts) = await _debtService.SplitExpenseAsync(userId, request);
        if (!success)
        {
            return BadRequest(new { message });
        }
        return Ok(new { message, debts });
    }

    [HttpGet("summary")]
    public async Task<IActionResult> GetSummary()
    {
        var userId = GetCurrentUserId();
        var summary = await _debtService.GetNetBalanceSummaryAsync(userId);
        return Ok(summary);
    }

    [HttpGet]
    public async Task<IActionResult> GetDebts([FromQuery] string? status, [FromQuery] bool asCreditor = true)
    {
        var userId = GetCurrentUserId();
        var debts = await _debtService.GetDebtsAsync(userId, status, asCreditor);
        return Ok(debts);
    }

    [HttpGet("by-person")]
    public async Task<IActionResult> GetDebtsByPerson([FromQuery] bool asCreditor = true)
    {
        var userId = GetCurrentUserId();
        var result = await _debtService.GetDebtsGroupedByPersonAsync(userId, asCreditor);
        return Ok(result);
    }

    [HttpPost("auto-settle")]
    public async Task<IActionResult> AutoSettle([FromBody] AutoSettleRequestDto request)
    {
        var userId = GetCurrentUserId();
        var (success, message, settledDebt) = await _debtService.AutoSettleByMessageAsync(userId, request);
        if (!success)
        {
            return BadRequest(new { message });
        }
        return Ok(new { message, settledDebt });
    }

    [HttpPost("{id}/manual-settle")]
    public async Task<IActionResult> ManualSettle(Guid id)
    {
        var userId = GetCurrentUserId();
        var (success, message) = await _debtService.ManualSettleAsync(userId, id);
        if (!success)
        {
            return BadRequest(new { message });
        }
        return Ok(new { message });
    }

    [HttpPost("remind-person/{targetUserId}")]
    public async Task<IActionResult> RemindPerson(Guid targetUserId)
    {
        var creditorId = GetCurrentUserId();
        var (success, message) = await _debtService.SendPersonDebtsReminderAsync(creditorId, targetUserId);
        return Ok(new { success, message });
    }

        [HttpPost("remind-simplified")]
    public async Task<IActionResult> RemindSimplified([FromBody] RemindSimplifiedDebtDto dto)
    {
        var creditorId = GetCurrentUserId();
        var (success, message) = await _debtService.SendSimplifiedDebtReminderAsync(creditorId, dto.DebtorId, dto.Amount, dto.GroupName);
        return Ok(new { success, message });
    }

    [HttpGet("simplify")]
    public async Task<IActionResult> GetSimplifiedDebts([FromQuery] Guid? groupId)
    {
        var userId = GetCurrentUserId();
        var result = await _debtService.SimplifyDebtsAsync(groupId, groupId.HasValue ? null : userId);
        return Ok(result);
    }
}
